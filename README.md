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
    gaming["gaming.nix (Steam / WiVRn)"]
  end

  o25l --> osCommon
  o25l --> nvidia
  o25l --> gaming
  e14 --> osCommon

  subgraph Home["ユーザ構成（Home Manager）"]
    user["home/user.nix"]
    agents["modules/home/agents/"]
    cli["modules/home/cli.nix (direnv / starship / openssl)"]
    mozc["modules/home/mozc/"]
    subgraph Stacks["modules/home/stacks/（個別切替可）"]
      sBrowser["browser.nix (Chrome)"]
      sComm["communication.nix (Discord)"]
      sDev["dev.nix (VS Code / AI CLI・アプリ)"]
      sRemote["remote.nix (SSH / RDP / rsync / sshfs)"]
      s3dp["3dp.nix (Bambu Studio)"]
      sVrc["vrcdev.nix (Unity Hub / ALCOM)"]
      sMedia["media.nix (Spotify, 既定無効)"]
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

| パス | 役割 |
|---|---|
| `flake.nix` / `flake.lock` | 入力の rev 固定、`nixosConfigurations`、`devShells`、`checks` の入口 |
| `hosts/<host>/` | ホスト固有の `imports` 選択、`hostName`、LUKS / マウント、`hardware-configuration.nix` |
| `modules/nixos/` | OS モジュール群（`base`（`telemetry` を内包）・`desktop/gnome`・`gaming`・`japanese`・`nvidia`・`secureboot`・`ssh`・`virtualisation`） |
| `modules/common/` | NixOS / Home Manager 共通定義（`telemetry.nix`） |
| `home/user.nix` | Home Manager のルート構成（Git / `gh` / SSH クライアント・GNOME `dconf`・拡張） |
| `modules/home/` | ユーザ領域モジュール（`agents/`・`cli.nix`・`mozc/`・用途別 `stacks/`） |
| `pkgs/` | digest 固定の公式バイナリ（`antigravity`・`antigravity-cli`・`antigravity-ide`・`bambu-studio`・`claude-desktop`・`claude-code`・`orca`・`starship`・`vscode`） |
| `tests/e2e.nix` | QEMU 2 VM による E2E テスト（オンデマンド SSH・動的 FW・mDNS・Starship 等） |
| `.github/workflows/` | CI（`check.yml`: 構成評価・lint・gitleaks、`e2e.yml`: VM E2E テスト） |
| `.envrc` | `direnv` 用の `use flake` 定義 |
| `docs/` | 仕様・図解（[docs/index.md](docs/index.md)）および導入・復旧手順（[docs/setup.md](docs/setup.md)）、ゲーム環境の運用手順（[docs/gaming.md](docs/gaming.md)） |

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

実機へ適用する前に、ホスト構成を VM で、ユーザ環境をコンテナで起動して確かめられる（[docs/vm.md](docs/vm.md)）。

```bash
nix run .#vm-e14                    # ホスト構成を QEMU VM で起動する（状態はリポジトリの .work/vm/ に保存）
nix build .#container-home && ./result | docker load
docker run --rm -it nixos-config-home:latest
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
- [docs/gaming.md](docs/gaming.md) — 専用ユーザによる Steam・VRChat・WiVRn の隔離構成と運用手順
- [AGENTS.md](AGENTS.md) — coding agent 向けの作業規約

## ライセンス

[Apache License 2.0](LICENSE)
