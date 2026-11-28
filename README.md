# nixos-config

複数ホストの環境を NixOS（flakes + home-manager）で宣言的に管理する構成である。環境の汚染を防ぎ、買い替えや再インストール時の再構築を容易にすることを目的とする。

共通の開発環境（Nix 開発シェル、コンテナ、WSL）は [sabas0ba/dotfiles](https://github.com/sabas0ba/dotfiles) が管理する。本リポジトリは NixOS ホストの system 構成を担当する。

## ホスト

| ホスト | 機種 | 状態 |
|---|---|---|
| o25l | HP OMEN 25L（RTX 2070 SUPER） | 導入済み |
| e14 | ThinkPad E14 | 未対応 |

## 構成

```
.github/workflows/check.yml      CI（nix flake check と gitleaks 履歴走査）
flake.nix                        入力（rev 固定）、nixosConfigurations、devShell、checks
hosts/<host>/default.nix         imports の選択、hostName、stateVersion、LUKS 設定
modules/common/telemetry.nix     telemetry・データ収集無効化の環境変数一覧
modules/nixos/base.nix           全ホスト共通
modules/nixos/desktop/gnome.nix  GDM + GNOME、xkb、printing、PipeWire
modules/nixos/japanese.nix       ibus + mozc、CJK フォント
modules/nixos/nvidia.nix         NVIDIA ドライバ
modules/nixos/secureboot.nix     Lanzaboote による Secure Boot と systemd initrd
modules/nixos/virtualisation.nix Docker・Podman・QEMU/KVM・libvirt + virt-manager
modules/home/agents/             coding agent の共通規約、Claude Code 設定、telemetry 無効化
modules/home/cli.nix             bash・vim・tmux・CLI ツール・シリアルコンソール関連
modules/home/mozc/               Mozc の宣言的設定（スペース・数値の半角固定）
home/user.nix                    home-manager の構成
```

ホストファイルは「どのモジュールを imports するか」を選ぶだけにし、ホスト固有の設定を共通モジュールへ書かない。共通設定は `lib.mkDefault` で書き、ホスト側で上書きできるようにする。

## 使い方

flake は git が追跡しているファイルしか読まない。新規ファイルは `git add` してから評価する。

### 検証

`nix flake check` を唯一の検証入口とする。構成の評価に加え、`nixfmt`（RFC 166）による整形、`statix`、`deadnix` を実行する。

```bash
nix flake check
nix fmt           # 整形を適用する
nix develop       # 各ツールを個別に実行する場合
```

### 適用

```bash
sudo nixos-rebuild boot --flake .#o25l   # 世代を作り、次回起動から適用する
sudo nixos-rebuild switch --flake .#o25l # 即時適用する
```

`nixos-rebuild build` は適用しない。世代を作らず `./result` の symlink を作るだけである。

デスクトップ関連の変更では `boot` と再起動を使う。GUI セッション中の `switch` は GDM を再起動し、セッションごと処理が中断されることがある。

適用の確認は次の 2 点で行う。

```bash
nixos-rebuild list-generations   # 先頭世代が新しいこと
readlink -f /run/current-system  # 新しいストアパスを指していること
```

### データ用ディスクの初期化（o25l）

`/scratch` および `/archive` は LUKS2 + btrfs で構成し、`crypttab` ではラベル（`scratch-luks` / `archive-luks`）で参照する。起動ごとに `nvme0n1` / `nvme1n1` の割り当てが入れ替わり得るため、初期化時は必ず `lsblk` と `/dev/disk/by-id/` で対象機種を確認してから指定する。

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

初回マウント後、一般利用者から書き込む場合は `sudo chown user:users /scratch /archive` で所有権を設定する。

### Secure Boot と TPM2 自動解除

`modules/nixos/secureboot.nix` を有効化したホストでは、Lanzaboote により署名済み UKI を生成し、`systemd` initrd と TPM2（PCR 7）で LUKS を自動解除する。

#### 初回導入手順

1. Secure Boot 鍵を生成する（`nixos-rebuild boot` の前に `/var/lib/sbctl` を用意する）。初回はシステム PATH に `sbctl` が未導入のため、flake 内の固定済みパッケージを直接呼び出す。
   ```bash
   sudo nix run '.#nixosConfigurations.<host>.pkgs.sbctl' -- create-keys
   ```
   ※ すでに `sbctl` が導入済みであれば `sudo sbctl create-keys` でよい。
2. 構成を反映し、署名済み UKI が生成されたことを確認する（この時点では Secure Boot は無効のまま再起動して `systemd` initrd + Lanzaboote UKI での起動を確認する）。
   ```bash
   sudo nixos-rebuild boot --flake .#<host>
   sudo nix run '.#nixosConfigurations.<host>.pkgs.sbctl' -- verify
   ```
   ※ `/boot/EFI/nixos/` 配下に旧 `systemd-boot` が残した未署名カーネルが出ることがあるが、Lanzaboote は `/boot/EFI/Linux/` 配下の署名済み UKI を起動するため問題ない。
3. UEFI 設定画面（`systemctl reboot --firmware-setup`）で Secure Boot を **Setup Mode**（キー消去 / Clear Secure Boot Keys）にし、Secure Boot は無効のまま NixOS を起動して鍵を登録する。GPU 等の Option ROM やマザーボード内蔵証明書を維持するため `--microsoft --firmware-builtin` を指定する（`--firmware-builtin` 非対応の機種では `--microsoft` のみ）。
   ```bash
   sudo sbctl status
   sudo sbctl enroll-keys --microsoft --firmware-builtin
   ```
4. AMI UEFI 等では OS 上で鍵登録しても再起動するまで `Setup Mode` の表示が更新されないことがある。一度 Secure Boot 無効のまま通常再起動し、`sudo sbctl status` で `Setup Mode: Disabled`（User Mode 定着）を確認する。その後 UEFI 画面へ入り、鍵のリセット等には触れず Secure Boot のみを **Enabled**（モード選択があれば **Custom**）にして再起動し、`bootctl status` で `Secure Boot: enabled (user)` を確認する。
5. Secure Boot 有効化後（PCR 7 確定後）に、各 LUKS デバイスへリカバリキーと TPM2 を登録する。既存のパスフレーズスロットは残す。
   ```bash
   # リカバリキーを作成し、安全なオフライン保管先へ控える
   sudo systemd-cryptenroll --recovery-key <luks-device>

   # TPM2 登録（デスクトップ o25l は PIN なし、ノート e14 は --tpm2-with-pin=yes を付与）
   sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 <luks-device>
   ```

#### 復旧手順（TPM2 自動解除が失敗した場合）

UEFI ファームウェア更新や Secure Boot 鍵の変更により PCR 7 の値が変わると TPM2 自動解除は失敗するが、そのまま通常の LUKS パスフレーズ入力へフォールバックする。

1. 既存のパスフレーズまたは控えておいたリカバリキーで起動・復号する。
2. 起動後、古い TPM2 スロットを差し替えて再登録する。
   ```bash
   sudo systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=7 <luks-device>
   ```
   ※ ノート PC（e14）では `--tpm2-with-pin=yes` を併せて指定する。

## 方針

依存（flake input、GitHub Actions）は revision または digest で一意に固定する。ブランチ名による参照は使用しない。

パスワードハッシュ、Wi-Fi PSK、トークン、秘密鍵をリポジトリに書かない。秘密情報を Nix 式へ読み込まない（`builtins.readFile` 等は Nix store に平文で残る）。

`hardware-configuration.nix` は `nixos-generate-config` の生成物であり、再生成結果と比較できる状態を保つため整形と静的解析の対象外とする。

## 文書

- [AGENTS.md](AGENTS.md) — coding agent 向けの指示と恒久的な規約
- [docs/HANDOVER.md](docs/HANDOVER.md) — 現在の状況と残作業

## ライセンス

[Apache License 2.0](LICENSE)
