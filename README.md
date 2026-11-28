# nixos-config

複数ホストの NixOS 環境を Flakes と Home Manager で宣言的に管理するリポジトリである。OS 構成からデスクトップ・シェル・基本開発ツール・coding agent の運用規約まで、本リポジトリ単体でベース環境を完結させる。

※ 言語やプロジェクト固有の toolchain は各プロジェクト側の `flake.nix`（`nix develop`）に委ねる。

## ホスト

| ホスト | 機種 | 状態 |
|---|---|---|
| o25l | HP OMEN 25L（RTX 2070 SUPER） | 導入済み（Secure Boot + TPM2 有効） |
| e14 | ThinkPad E14 | 未導入 |

## 構成

```
.github/workflows/check.yml      CI（nix flake check と gitleaks 履歴走査）
flake.nix                        入力（rev 固定）、nixosConfigurations、devShell、checks
hosts/<host>/default.nix         ホスト固有の imports、hostName、LUKS / マウント設定
modules/common/telemetry.nix     telemetry 無効化の環境変数（単一情報源）
modules/nixos/base.nix           全ホスト共通（nix、boot、locale、user、nix-ld、/etc/codex/config.toml）
modules/nixos/desktop/gnome.nix  GDM + GNOME、xkb、printing、PipeWire
modules/nixos/japanese.nix       ibus + mozc、CJK フォント
modules/nixos/nvidia.nix         NVIDIA ドライバ
modules/nixos/secureboot.nix     Lanzaboote による Secure Boot と systemd initrd
modules/nixos/virtualisation.nix Docker・Podman・QEMU/KVM・libvirt + virt-manager
modules/home/agents/             coding agent の共通規約、Claude Code 設定、telemetry 無効化
modules/home/cli.nix             bash・vim・tmux・開発 CLI・シリアルコンソール関連
modules/home/mozc/               Mozc の宣言的設定（スペース・数値の半角固定）
home/user.nix                    home-manager の構成（アプリ・Git / gh・GNOME dconf）
pkgs/antigravity-cli.nix         Antigravity CLI（agy）の digest 固定パッケージ
```

ホスト定義は必要なモジュールの `imports` 選択に留め、共通モジュールにホスト固有設定を書かない。共通の既定値は `lib.mkDefault` で定義し、ホスト側で上書きできる形を保つ。

## 使い方

Flake は git の追跡対象のみを評価する。新規ファイルは `git add` してから検証・適用する。

### 検証

`nix flake check` で構成の評価、`nixfmt`（RFC 166）、`statix`、`deadnix`、`gitleaks` を一括実行する。

```bash
nix flake check
nix fmt           # 整形を適用
nix develop       # 各ツールを個別に実行する場合
```

### 適用

```bash
sudo nixos-rebuild boot --flake .#o25l    # 世代を作成し次回起動から適用
sudo nixos-rebuild switch --flake .#o25l  # 即時適用
```

- `nixos-rebuild build` は `./result` を生成するだけで世代を作成しない。
- デスクトップや起動周り・グループ権限の変更は `boot` と再起動で適用する（GUI セッション中の `switch` は GDM 再起動で中断されることがある）。

適用後の確認:

```bash
nixos-rebuild list-generations | head -n 5
readlink -f /run/current-system
```

### データ用ディスクの初期化（o25l）

`/scratch`・`/archive` は LUKS2 + btrfs で構成し、`crypttab` ではラベル（`scratch-luks` / `archive-luks`）で参照する。起動ごとに `nvme0n1` / `nvme1n1` の番号が入れ替わり得るため、操作前に必ず `lsblk` と `/dev/disk/by-id/` で対象機種を確認する。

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

### Secure Boot と TPM2 自動解除

`modules/nixos/secureboot.nix` を有効化したホストでは、Lanzaboote で署名済み UKI を生成し、`systemd` initrd と TPM2（PCR 7）で LUKS を自動解除する。

#### 初回導入手順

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

   # TPM2 登録（デスクトップ o25l は PIN なし、ノート e14 は --tpm2-with-pin=yes を付与）
   sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 <luks-device>
   ```

#### 復旧手順（TPM2 自動解除が失敗した場合）

UEFI 更新や Secure Boot 鍵の変更で PCR 7 が変わると自動解除は失敗し、通常のパスフレーズ入力へフォールバックする。

1. 既存のパスフレーズまたはリカバリキーで復号・起動する。
2. 起動後に古い TPM2 スロットを差し替えて再登録する。
   ```bash
   sudo systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=7 <luks-device>
   ```
   ※ ノート PC（e14）では `--tpm2-with-pin=yes` を併せて指定する。

### Antigravity CLI（`agy`）の更新

[pkgs/antigravity-cli.nix](pkgs/antigravity-cli.nix) は公式 auto-updater manifest の URL と `sha512`（SRI 形式）で固定している。更新時は manifest から `version`・`url`・`sha512` を確認し、`nix hash convert --hash-algo sha512 --to sri <sha512>` で変換して反映する。

```bash
curl -s https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/linux_amd64.json
```

## 方針

- Flake input・GitHub Actions・外部配布物はすべて revision または digest で一意に固定し、ブランチ参照を用いない。
- 秘密情報（パスワードハッシュ、Wi-Fi PSK、トークン、秘密鍵）をリポジトリに含めない。Nix 式への `builtins.readFile` 等による読み込みも行わない。
- `hardware-configuration.nix` は `nixos-generate-config` の生成物と比較できるよう整形・静的解析の対象外とする。

## 文書

- [AGENTS.md](AGENTS.md) — coding agent 向けの作業規約
- [docs/HANDOVER.md](docs/HANDOVER.md) — 残作業とホスト固有メモ

## ライセンス

[Apache License 2.0](LICENSE)
