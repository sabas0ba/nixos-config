# nixos-config

[![Check](https://github.com/sabas0ba/nixos-config/actions/workflows/check.yml/badge.svg)](https://github.com/sabas0ba/nixos-config/actions/workflows/check.yml)

複数ホストの NixOS 環境を Flakes と Home Manager で宣言的に管理するリポジトリである。OS 構成からデスクトップ・シェル・基本開発ツール・coding agent の運用規約まで、本リポジトリ単体でベース環境を完結させる。

※ 言語やプロジェクト固有の toolchain は各プロジェクト側の `flake.nix`（`nix develop`）に委ねる。

## ホスト

| ホスト | 機種 | 状態 |
|---|---|---|
| o25l | HP OMEN 25L（RTX 2070 SUPER） | 導入済み（Secure Boot + TPM2 有効） |
| e14 | ThinkPad E14 Gen 5 | 導入済み（Secure Boot + TPM2 有効） |

## 構成

```mermaid
flowchart TB
  subgraph Inputs["Flake Inputs（rev 固定）"]
    nixpkgs["nixpkgs (nixos-26.05)"]
    hm["home-manager (follows nixpkgs)"]
    lanzaboote["lanzaboote (v1.1.0)"]
  end

  flake["flake.nix"]
  Inputs --> flake

  subgraph Hosts["ホスト定義（hosts/）"]
    o25l["hosts/o25l (NVIDIA + データ盤)"]
    e14["hosts/e14 (Goodix 指紋 + 電源管理)"]
  end

  flake --> o25l
  flake --> e14

  subgraph NixOS["OS モジュール（modules/nixos/）"]
    osCommon["base / desktop/gnome / japanese / secureboot / ssh / virtualisation"]
    nvidia["nvidia.nix"]
  end

  o25l --> osCommon
  o25l --> nvidia
  e14 --> osCommon

  subgraph Home["ユーザ構成（Home Manager）"]
    user["home/user.nix"]
    agents["modules/home/agents/"]
    cli["modules/home/cli.nix (direnv / starship / openssl)"]
    mozc["modules/home/mozc/"]
    subgraph Stacks["modules/home/stacks/（個別無効化可）"]
      sBrowser["browser.nix (Chrome)"]
      sDev["dev.nix (VS Code / AI CLI・アプリ)"]
      sRemote["remote.nix (SSH / RDP / rsync / sshfs)"]
      s3dp["3dp.nix (Bambu Studio)"]
    end
  end

  flake --> user
  user --> agents
  user --> cli
  user --> mozc
  user --> Stacks

  pkgs["pkgs/*.nix（digest 固定バイナリ）"]
  cli --> pkgs
  sDev --> pkgs
  s3dp --> pkgs

  ssot["modules/common/telemetry.nix（SSOT）"]
  ssot -.-> osCommon
  ssot -.-> agents
  ssot -.-> flake
```

```
.envrc                           direnv 用の `use flake` 定義（.direnv/ は git ignore）
.github/workflows/check.yml      CI（nix flake check と gitleaks 履歴走査）
.github/workflows/e2e.yml        CI（QEMU VM による 2 ノード E2E テスト）
flake.nix                        入力（rev 固定）、nixosConfigurations、devShell、checks
hosts/<host>/default.nix         ホスト固有の imports、hostName、LUKS / マウント設定
modules/common/telemetry.nix     telemetry 無効化の環境変数（単一情報源）
modules/nixos/base.nix           全ホスト共通（nix、boot、locale、user、nix-ld、/etc/codex/config.toml）
modules/nixos/desktop/gnome.nix  GDM + GNOME、xkb、printing、PipeWire
modules/nixos/japanese.nix       ibus + mozc、CJK フォント
modules/nixos/nvidia.nix         NVIDIA ドライバ
modules/nixos/secureboot.nix     Lanzaboote による Secure Boot と systemd initrd
modules/nixos/ssh.nix            オンデマンド SSH サーバ（公開鍵認証専用・通常停止）
modules/nixos/virtualisation.nix Docker・Podman・QEMU/KVM・libvirt + virt-manager
modules/home/agents/             coding agent の共通規約、Claude Code 設定、telemetry 無効化
modules/home/cli.nix             bash・vim・tmux・開発 CLI・シリアルコンソール関連
modules/home/mozc/               Mozc の宣言的設定（スペース・数値の半角固定）
modules/home/stacks/             用途別ソフトウェアスタック（browser・dev・remote・3dp、個別に無効化可能）
home/user.nix                    home-manager の構成（Git / gh / SSH クライアント・GNOME dconf）
pkgs/antigravity-cli.nix         Antigravity CLI（agy）の digest 固定パッケージ
pkgs/bambu-studio.nix            Bambu Studio（v02.09.01.70）の digest 固定 AppImage パッケージ
pkgs/claude-desktop.nix          Claude Desktop の digest 固定パッケージ
pkgs/claude-code.nix             Claude Code CLI の digest 固定パッケージ
pkgs/starship.nix                Starship（v1.27.0）の digest 固定パッケージ
tests/e2e.nix                    NixOS VM E2E テスト（オンデマンド SSH・FW・mDNS・Starship 等）
docs/index.md                    アーキテクチャ図解・仕様・流用ガイド（GitHub Pages トップ）
docs/setup.md                    新規ホスト初期導入・ディスク初期化・Secure Boot / TPM2 導入および復旧手順
```

ホスト定義は必要なモジュールの `imports` 選択に留め、共通の既定値は `lib.mkDefault` で上書き可能に保つ。

## 使い方

新規ファイルは `git add` してから評価する（Flake は git 追跡対象のみを読む）。

```bash
# direnv による devShell（nixfmt / statix / deadnix / gitleaks）自動有効化（初回のみ）
direnv allow

# 検証（構成評価・nixfmt・statix・deadnix・gitleaks）
nix flake check
nix fmt

# 新規ホスト導入前の作業シェル（agy / claude / codex / google-chrome / vim）
nix --extra-experimental-features 'nix-command flakes' develop .#bootstrap

# 適用（通常は switch、起動周りやデスクトップ変更時は boot + 再起動）
sudo nixos-rebuild switch --flake .#o25l
sudo nixos-rebuild boot --flake .#o25l

# 適用確認
nixos-rebuild list-generations | head -n 5
readlink -f /run/current-system
```

`switch` と `boot` の使い分けは以下の通りである。

- `switch`: パッケージ、Home Manager 設定、一般サービス・timer、`nix.settings` の変更（即時反映）。
- `switch` + 再ログイン: `extraGroups` やセッション環境変数の変更（既存セッションへ反映させるため）。
- `boot` + 再起動: カーネル、initrd、Lanzaboote / Secure Boot、NVIDIA ドライバ、LUKS / マウント、GDM / GNOME の変更（実行中カーネルの切替や GUI セッション中断の回避）。

## 方針

- Flake input・GitHub Actions・外部配布物はすべて revision または digest で固定する。
- 秘密情報をリポジトリに含めない。全リポジトリ共通のグローバル `pre-commit` hook で `gitleaks git --staged` を実行する。
- 認証情報は平文ファイルを避け、OS keyring（Secret Service）に寄せる。
- `hardware-configuration.nix` は `nixos-generate-config` の生成物と比較できるよう整形・静的解析の対象外とする。

## 文書

- [docs/index.md](docs/index.md) — アーキテクチャ図解・ディレクトリ仕様・流用ガイド（GitHub Pages: `https://sabas0ba.github.io/nixos-config/`）
- [docs/setup.md](docs/setup.md) — 新規ホスト初期導入（clone〜初回適用）・ディスク初期化・Secure Boot / TPM2 の導入および復旧手順
- [AGENTS.md](AGENTS.md) — coding agent 向けの作業規約

## ライセンス

[Apache License 2.0](LICENSE)
