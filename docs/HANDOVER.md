# nixos-config 引き継ぎ資料

本書は `~/repos/nixos-config` の現在の状況と残作業を記録する。恒久的な規約（目的、構成、設計方針、作業規約、既知の注意点、秘密情報の扱い）は [AGENTS.md](../AGENTS.md) にあり、作業開始前にそちらを読むこと。

本書は残作業がなくなった時点で削除する予定である。

## 1. ホスト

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

## 2. 構成に関する補足

構成とモジュールの分担は [AGENTS.md](../AGENTS.md) を参照する。本書では現状に固有の点のみ記録する。

- `flake.nix` の home-manager 設定には `backupFileExtension = "backup"` を入れている。
- ユーザ名は `user`。nixpkgs は `nixos-26.05` 系。
- 追加を予定しているモジュール: `modules/nixos/laptop.nix`（e14 用、`networking.networkmanager.wifi.powersave = false;`）、`modules/nixos/japanese.nix`。

## 3. 完了済み

- o25l に NixOS をインストール（LUKS2 パスフレーズ解除、btrfs、GNOME、LTS カーネル）。
- flake 化して `nixos-rebuild switch --flake .#o25l` が通る状態。
- GNOME（GDM）起動、Chrome・Claude Code を home-manager で導入。
- デスクトップ設定の移植。`/etc/nixos/configuration.nix` から `services.xserver.xkb`、`services.printing`、PipeWire（`services.pulseaudio.enable = false` 込み）、`security.rtkit` を `desktop/gnome.nix` へ、`i18n.*` と `users.users.user.description` を `base.nix` へ移した。`programs.firefox` は不要と判断し移植していない。
- NVIDIA ドライバ。`gnome.nix` に混入していた NVIDIA 設定を `nvidia.nix` へ分離し、o25l の imports で有効化した。世代 6 で `nvidia-smi` 確認済み（RTX 2070 SUPER, driver 595.112.07）。
- `AGENTS.md` と `CLAUDE.md` を追加し、恒久的な規約を本書から移管した。`.gitignore` に `.work/` 等を追加した。
- devShell と `checks` を追加し、`nix flake check` で `nixfmt`・`statix`・`deadnix` を実行するようにした。全ファイルへ `nixfmt` を適用し、`statix` の指摘を解消した。
- flake input をブランチ参照からリビジョン固定へ変更した。

## 4. 残作業（推奨順）

各項目は branch を切って実施し、動作確認後にコミットする。

### 4.1 日本語入力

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

### 4.2 データ用ディスク（/scratch, /archive）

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

### 4.3 公開準備

- `LICENSE` を追加する。
- `.github/workflows/check.yml` で `nix flake check` と gitleaks（履歴全体）を実行する。action は commit SHA で固定する。
- gitleaks を `checks` に追加するか、`git-hooks.nix` を flake input に追加して pre-commit（staged）で実行するかを決める。`nixfmt`・`statix`・`deadnix` は `nix flake check` に入ったため、pre-commit での重複は不要である。
- 公開前に履歴全体をスキャンする。
- `README.md` を追加する。現在リポジトリの説明は `AGENTS.md` と本書にしかない。

### 4.4 e14 の追加

`hosts/e14/` を作成し、`base.nix`、`desktop/gnome.nix`、`laptop.nix`（＋ `japanese.nix`）を imports する。e14 の `hardware-configuration.nix` と LUKS 設定は e14 で生成されたものを使う。

### 4.5 Secure Boot と TPM2 自動解除（両ホスト）

1. `boot.initrd.systemd.enable = true;`
2. Lanzaboote を導入し、`sbctl` で鍵を作成・登録して Secure Boot を有効化する。
3. `systemd-cryptenroll` で TPM2 を登録する（PCR 7）。o25l は PIN なし、e14 は `--tpm2-with-pin=yes`。全ディスクでリカバリキーも作成する。
4. LUKS のパスフレーズスロットは残す。復旧手順を README に記載する。

### 4.6 home-manager の非推奨オプション

`nix flake check` で以下の警告が出ている。`home/user.nix` を新記法へ移す。

- `programs.git.userName` → `programs.git.settings.user.name`
- `programs.git.userEmail` → `programs.git.settings.user.email`

### 4.7 将来検討

- `services.openssh.enable`（公開鍵認証のみ）で他ホストから作業可能にする。
- sops-nix（age、ホスト鍵は ssh-to-age で導出）による秘密情報管理。必要になった時点で導入する。
- disko によるディスク構成の宣言化、impermanence。
