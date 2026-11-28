# nixos-config 引き継ぎ資料

本書は `~/repos/nixos-config` の作業を Claude Code へ引き継ぐための資料である。
作業開始前に全体を読み、末尾の「作業規約」に従うこと。

## 1. 目的

- 複数ホスト（o25l, e14）の環境を NixOS (flakes + home-manager) で宣言的に管理する。
- 環境の汚染を防ぎ、買い替え・再インストール時の再構築を容易にする。
- リポジトリは公開する前提で扱う。現時点では private だが、漏洩しても問題ない内容のみを置く。

## 2. ホスト

| ホスト | 機種 | 状態 |
|---|---|---|
| o25l | HP OMEN 25L（RTX 2070 SUPER） | NixOS 26.05 導入済み。flake 適用済み |
| e14 | ThinkPad E14（Wi-Fi は省電力無効が必要） | NixOS インストール予定または導入済み、flake 未適用 |

### o25l のディスク

| デバイス | 状態 | 用途 |
|---|---|---|
| nvme0n1（KIOXIA EXCERIA PLUS G2, 2TB） | ESP 1GiB（`/boot`, label `boot`）＋ LUKS2（label `nixos`）内 btrfs（`/`） | OS |
| nvme1n1（KIOXIA EXCERIA G2, 2TB） | 未設定（旧 Windows の NTFS が残存） | `/scratch` 予定 |
| sda（TOSHIBA DT01ACA200, 2TB HDD） | 未設定（旧 NTFS が残存） | `/archive` 予定 |

## 3. リポジトリ構成

```
nixos-config/
├── flake.nix                    # mkHost で nixosConfigurations を生成
├── flake.lock
├── .gitignore                   # result, result-*
├── hosts/
│   └── o25l/
│       ├── default.nix          # imports 選択、hostName、stateVersion、LUKS 設定
│       └── hardware-configuration.nix
├── modules/
│   ├── nixos/
│   │   ├── base.nix             # 全ホスト共通（nix 設定、boot、locale、user、NetworkManager、zram、allowUnfree）
│   │   ├── desktop/gnome.nix    # GDM + GNOME、xkb、printing、PipeWire（差し替え可能な単位）
│   │   └── nvidia.nix           # o25l 用。o25l の imports で有効
│   └── home/                    # 未使用（共通 home モジュール用）
└── home/
    └── user.nix                 # home-manager（xdg.userDirs, git, google-chrome, claude-code）
```

- flake.nix の home-manager 設定には `backupFileExtension = "backup"` を入れている。
- ユーザ名は `user`。nixpkgs は `nixos-26.05` 系。

### 設計方針

- ホストファイルは「どのモジュールを imports するか」を選ぶだけにする。
- 共通設定は `lib.mkDefault` で書き、ホスト側で上書きできるようにする。
- 予定しているモジュール: `modules/nixos/laptop.nix`（e14 用、`networking.networkmanager.wifi.powersave = false;`）、`modules/nixos/japanese.nix`。
- 非 NixOS 環境向けに `homeConfigurations` を将来追加できる構成を保つ。

## 4. 完了済み

- o25l に NixOS をインストール（LUKS2 パスフレーズ解除、btrfs、GNOME、LTS カーネル）。
- flake 化して `nixos-rebuild switch --flake .#o25l` が通る状態。
- GNOME（GDM）起動、Chrome・Claude Code を home-manager で導入。
- デスクトップ設定の移植（旧 5.1）。`/etc/nixos/configuration.nix` から `services.xserver.xkb`、
  `services.printing`、PipeWire（`services.pulseaudio.enable = false` 込み）、`security.rtkit` を
  `desktop/gnome.nix` へ、`i18n.*` と `users.users.user.description` を `base.nix` へ移した。
  `programs.firefox` は不要と判断し移植していない。
- NVIDIA ドライバ（旧 5.3）。`gnome.nix` に混入していた NVIDIA 設定を `nvidia.nix` へ分離し、
  o25l の imports で有効化した。世代 6 で `nvidia-smi` 確認済み（RTX 2070 SUPER, driver 595.112.07）。

## 5. 残作業（推奨順）

各項目は branch を切って実施し、動作確認後にコミットする。

### 5.1 日本語入力

`modules/nixos/japanese.nix` を作成し、o25l の imports に追加する。

```nix
{ pkgs, ... }: {
  i18n.inputMethod = {
    enable = true;
    type = "ibus";
    ibus.engines = with pkgs.ibus-engines; [ mozc ];
  };
  fonts.packages = with pkgs; [ noto-fonts-cjk-sans noto-fonts-cjk-serif ];
}
```

適用後、GNOME の設定で入力ソース「Japanese (Mozc)」を追加する（利用者が手動で行う）。

### 5.2 データ用ディスク（/scratch, /archive）

インストーラでは触れていない。以下を利用者の確認のうえで実施する（破壊的操作）。

```sh
sudo wipefs -a /dev/nvme1n1
sudo cryptsetup luksFormat --label scratch-luks /dev/nvme1n1
sudo cryptsetup open /dev/nvme1n1 scratch
sudo mkfs.btrfs -L scratch /dev/mapper/scratch

sudo wipefs -a /dev/sda
sudo cryptsetup luksFormat --label archive-luks /dev/sda
sudo cryptsetup open /dev/sda archive
sudo mkfs.btrfs -L archive /dev/mapper/archive
```

`hosts/o25l/default.nix` に追加:

```nix
environment.etc.crypttab.text = ''
  scratch LABEL=scratch-luks none tpm2-device=auto,nofail
  archive LABEL=archive-luks none tpm2-device=auto,nofail
'';
fileSystems."/scratch" = { device = "/dev/mapper/scratch"; fsType = "btrfs";
  options = [ "compress=zstd" "noatime" "nofail" ]; };
fileSystems."/archive" = { device = "/dev/mapper/archive"; fsType = "btrfs";
  options = [ "compress=zstd" "noatime" "nofail" ]; };
```

デバイス名は実行前に `/dev/disk/by-id/` で再確認する。手順は README にも記録する。

### 5.3 公開準備

- `LICENSE` を追加する。
- `git-hooks.nix` を flake input に追加し、pre-commit で gitleaks（staged）と nixfmt を実行する。
- `.github/workflows/check.yml` で `nix flake check` と gitleaks（履歴全体）を実行する。action は commit SHA で固定する。
- 公開前に履歴全体をスキャンする。

### 5.4 e14 の追加

`hosts/e14/` を作成し、`base.nix`、`desktop/gnome.nix`、`laptop.nix`（＋ `japanese.nix`）を imports する。
e14 の `hardware-configuration.nix` と LUKS 設定は e14 で生成されたものを使う。

### 5.5 Secure Boot と TPM2 自動解除（両ホスト）

1. `boot.initrd.systemd.enable = true;`
2. Lanzaboote を導入し、`sbctl` で鍵を作成・登録して Secure Boot を有効化する。
3. `systemd-cryptenroll` で TPM2 を登録する（PCR 7）。o25l は PIN なし、e14 は `--tpm2-with-pin=yes`。全ディスクでリカバリキーも作成する。
4. LUKS のパスフレーズスロットは残す。復旧手順を README に記載する。

### 5.6 home-manager の非推奨オプション

`nix flake check` で以下の警告が出ている。`home/user.nix` を新記法へ移す。

- `programs.git.userName` → `programs.git.settings.user.name`
- `programs.git.userEmail` → `programs.git.settings.user.email`

### 5.7 将来検討

- `services.openssh.enable`（公開鍵認証のみ）で他ホストから作業可能にする。
- sops-nix（age、ホスト鍵は ssh-to-age で導出）による秘密情報管理。必要になった時点で導入する。
- disko によるディスク構成の宣言化、impermanence。

## 6. 既知の注意点

- flake は git が追跡しているファイルしか読まない。新規ファイルは必ず `git add` してから評価する。
- `flake.nix` はリポジトリ直下に置く（一度 `home/` に誤配置して評価に失敗した）。
- GUI セッション中の `nixos-rebuild switch` は GDM を再起動し、セッションごと処理が中断されることがある。
  デスクトップ関連の変更は `nixos-rebuild boot` ＋ 再起動、または TTY から `switch` を実行する。
- `nixos-rebuild build` は**適用しない**。世代を作らず `./result` の symlink を作るだけである。
  `boot` は世代を作り次回起動から適用、`switch` は即時適用。適用したつもりで `build` を実行すると、
  再起動しても旧世代のままになる。適用の確認は `nixos-rebuild list-generations` の先頭世代と、
  `readlink -f /run/current-system` が新しいストアパスを指しているかで行う。
- ホスト名変更後に Chrome が起動しない場合は `~/.config/google-chrome/Singleton*` を削除する。
- home-manager は既存ファイルを上書きしない。`backupFileExtension` で `.backup` に退避される。
- `/etc/nixos/` はインストーラ生成物の参照用であり、編集しない。

## 7. 秘密情報の扱い

- パスワードハッシュ、Wi-Fi PSK、トークン、秘密鍵をリポジトリに書かない。
- 秘密情報を Nix 式へ読み込まない（`builtins.readFile` 等は Nix store に平文で残る）。
- ディスク UUID 等は秘密ではないが、可能な限りラベル指定とする。
- git の identity は dotfiles の `nix/home.nix` に合わせ、`sabas0ba` / `sabas0ba@outlook.com` を使う。公開リポジトリの履歴に残ることは許容する。

## 8. 作業規約

- 共通の開発規約は https://github.com/sabas0ba/dotfiles の `CLAUDE.md` に従う。
- 応答・文書は日本語、技術文書調。
- branch を切って作業し、Conventional Commits でコミットする。
- `sudo` を伴うコマンド、ディスクの初期化、`nixos-rebuild` の実行前には利用者の確認を取る。
- 依存（flake input、GitHub Actions）はハッシュ／SHA で固定する。外部スクリプトの実行や、パッケージ・依存の追加は事前に確認する。
- 書き捨てスクリプトや長いワンライナーを用いない。手順は README に明文化する。
