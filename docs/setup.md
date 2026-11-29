# セットアップ・復旧手順

新規ホストの初期導入（`git clone` から初回適用まで）、データ用ディスクの初期化、Secure Boot および TPM2 自動解除の手順をまとめる。

## 新規ホストの初期導入（clone〜初回適用）

NixOS の初期インストール直後（`git` および Flakes 未有効化）の状態から本リポジトリを導入する手順である。

1. リポジトリを取得する（プライベートリポジトリの場合は `nix-shell -p git gh` で一時認証するか、SSH 鍵を登録してから SSH URL で clone する）。

   ```bash
   mkdir -p ~/repos
   nix-shell -p git --run 'git clone https://github.com/sabas0ba/nixos-config.git ~/repos/nixos-config'
   cd ~/repos/nixos-config
   ```

2. 構成適用前の作業用に `bootstrap` シェルを起動する。`agy`・`claude`・`codex`・`google-chrome-stable`・`vim`・`git`・`gh` および検証ツール一式が `PATH` に入り、`modules/common/telemetry.nix` の環境変数も自動設定される。

   ```bash
   nix --extra-experimental-features 'nix-command flakes' develop .#bootstrap
   ```

   ※ 単一ツールのみ起動する場合は `nix --extra-experimental-features 'nix-command flakes' run .#<package>`（`antigravity-cli`・`claude-code`・`codex`・`google-chrome`・`vim`）を使用する。

3. 対象ホストの定義を追加する（既存ホストを流用する場合は手順 4 へ進む）。
   - `/etc/nixos/hardware-configuration.nix` を `hosts/<host>/hardware-configuration.nix` へコピーする。
   - `hosts/o25l/default.nix` を参考に `hosts/<host>/default.nix` を作成し、必要な `modules/nixos/*` と `networking.hostName`・`system.stateVersion` を記述する。Secure Boot（`secureboot.nix`）は初回起動確認後に追加する。
   - ディスク暗号化ありでインストールした場合は、`/etc/nixos/configuration.nix` の `boot.initrd.luks.devices` 定義を `hosts/<host>/default.nix` へ転記する。
   - `flake.nix` の `nixosConfigurations` に `<host> = mkHost "<host>";` を追加する。

4. 検証して初回適用し、再起動する（Flake は git 追跡対象のみを読むため新規ファイルは必ず `git add` する）。

   ```bash
   git add hosts/<host> flake.nix
   nix --extra-experimental-features 'nix-command flakes' flake check
   sudo nixos-rebuild boot --flake .#<host>
   ```

   再起動後は `git`・Flakes・Home Manager・coding agent 共通規約・グローバル `gitleaks` pre-commit hook がすべて有効になる。

## データ用ディスクの初期化（o25l）

`/scratch`・`/archive` は LUKS2 + btrfs で構成し、`crypttab` ではラベル（`scratch-luks` / `archive-luks`）で参照する。起動ごとに `nvme0n1` / `nvme1n1` の番号が入れ替わり得るため、操作前に `lsblk` と `/dev/disk/by-id/` で対象機種を確認する。

```bash
lsblk -o NAME,SIZE,FSTYPE,LABEL,MODEL,MOUNTPOINTS
ls -l /dev/disk/by-id/
```

対象ディスクごとに以下を 1 コマンドずつ実行する（破壊的操作）。

```bash
sudo wipefs -a /dev/disk/by-id/<対象ディスク>
sudo cryptsetup luksFormat --label <luks-label> /dev/disk/by-id/<対象ディスク>
sudo cryptsetup open /dev/disk/by-id/<対象ディスク> <name>
sudo mkfs.btrfs -L <fs-label> /dev/mapper/<name>
sudo cryptsetup close <name>
```

初回マウント後、一般ユーザから書き込む場合は `sudo chown user:users /scratch /archive` で所有権を設定する。

## Secure Boot と TPM2 自動解除

`modules/nixos/secureboot.nix` を有効化したホストでは、Lanzaboote で署名済み UKI を生成し、`systemd` initrd と TPM2（PCR 7）で LUKS を自動解除する。

### 初回導入手順

1. Secure Boot 鍵を生成する（`nixos-rebuild boot` の前に `/var/lib/sbctl` を用意する）。初回は PATH に `sbctl` が未導入のため flake 内の固定済みパッケージを使う。
   ```bash
   sudo nix run '.#nixosConfigurations.<host>.pkgs.sbctl' -- create-keys
   ```
2. 構成を反映し、署名済み UKI の生成を確認する（この時点では Secure Boot 無効のまま再起動し、`systemd` initrd + Lanzaboote UKI での起動を確認する）。
   ```bash
   sudo nixos-rebuild boot --flake .#<host>
   sudo nix run '.#nixosConfigurations.<host>.pkgs.sbctl' -- verify
   ```
   ※ `/boot/EFI/nixos/` 配下に旧 `systemd-boot` 由来の未署名カーネルが残ることがあるが、Lanzaboote は `/boot/EFI/Linux/` の署名済み UKI を起動するため無視してよい。
3. UEFI 設定画面（`systemctl reboot --firmware-setup`）で Secure Boot キーを消去（Setup Mode）し、Secure Boot 無効のまま NixOS を起動して鍵を登録する。Option ROM やマザーボード内蔵証明書を保持するため `--microsoft --firmware-builtin` を指定する（非対応機種では `--microsoft` のみ）。
   ```bash
   sudo sbctl status
   sudo sbctl enroll-keys --microsoft --firmware-builtin
   ```
4. AMI UEFI 等では鍵登録後も再起動まで `Setup Mode` 表示が更新されないことがある。一度 Secure Boot 無効のまま再起動して `sudo sbctl status` で `Setup Mode: Disabled` を確認してから UEFI 画面へ入り、鍵のリセットには触れず Secure Boot のみを **Enabled**（モード選択があれば **Custom**）にして再起動する。起動後に `bootctl status` で `Secure Boot: enabled (user)` を確認する。
5. Secure Boot 有効化後（PCR 7 確定後）に、各 LUKS デバイスへリカバリキーと TPM2 を登録する。既存のパスフレーズスロットは残す。
   ```bash
   # リカバリキーを作成し、安全なオフライン保管先へ控える
   sudo systemd-cryptenroll --recovery-key <luks-device>

   # TPM2 登録（既定は PIN なしの自動解除。持ち出し時の起動前認証を追加する場合は --tpm2-with-pin=yes を付与）
   sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 <luks-device>
   ```

### 復旧手順（TPM2 自動解除が失敗した場合）

UEFI 更新や Secure Boot 鍵の変更で PCR 7 が変わると自動解除は失敗し、通常のパスフレーズ入力へフォールバックする。

1. 既存のパスフレーズまたはリカバリキーで復号・起動する。
2. 起動後に古い TPM2 スロットを差し替えて再登録する。
   ```bash
   sudo systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=7 <luks-device>
   ```
   ※ 起動前 PIN を併用する構成では `--tpm2-with-pin=yes` を併せて指定する。

## ホスト間リモート接続（オンデマンド SSH・ファイル転送・RDP）

`modules/nixos/ssh.nix` により、`sshd` は公開鍵認証専用かつ通常停止状態になっている。接続を受けたい側でのみ一時起動し、終了後に停止する（再起動でも自動で閉じる）。

1. **リモート接続用の SSH 鍵を各ホストで作成し、公開鍵を登録する**（GitHub 用の鍵とは分離する）:
   ```bash
   ssh-keygen -t ed25519 -C "user@<host>-remote" -f ~/.ssh/id_ed25519_remote
   cat ~/.ssh/id_ed25519_remote.pub
   ```
   出力された `.pub` の 1 行を `modules/nixos/ssh.nix` の `users.users.user.openssh.authorizedKeys.keys` へ追記して適用する。

2. **受け側ホストで一時的に SSH を開く**:
   ```bash
   sudo systemctl start sshd
   # 使い終わったら閉じる
   sudo systemctl stop sshd
   ```

3. **接続・ファイル転送・RDP**:
   ```bash
   # SSH 接続
   ssh -i ~/.ssh/id_ed25519_remote user@<target-ip>

   # ファイル転送（rsync）
   rsync -avz -e 'ssh -i ~/.ssh/id_ed25519_remote' <src> user@<target-ip>:<dst>

   # リモートディレクトリのマウント（sshfs）
   sshfs -o IdentityFile=~/.ssh/id_ed25519_remote user@<target-ip>:/archive ~/mnt

   # RDP（受け側で GNOME 設定の「リモートデスクトップ」を ON にし、SSH トンネル越しに GNOME Connections から 127.0.0.1:13389 へ接続）
   ssh -i ~/.ssh/id_ed25519_remote -N -L 13389:127.0.0.1:3389 user@<target-ip>
   ```
