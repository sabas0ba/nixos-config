# nixos-config

[![Check](https://github.com/sabas0ba/nixos-config/actions/workflows/check.yml/badge.svg)](https://github.com/sabas0ba/nixos-config/actions/workflows/check.yml)

複数ホストの NixOS 環境を Flakes と Home Manager で宣言的に管理するリポジトリである。OS 構成・デスクトップ・シェル・基本開発ツール・coding agent の運用規約までをベース環境として管理する（言語やプロジェクト固有の toolchain は各リポジトリの `flake.nix` に委ねる）。

## クイックスタート

Flake は git の追跡対象のみを評価する。新規ファイルは `git add` してから実行する。

```bash
# 開発シェル（nixfmt / statix / deadnix / gitleaks）の自動有効化（初回のみ）
direnv allow

# 検証と整形
nix flake check
nix fmt

# 構成の適用（通常は switch、カーネル・起動・デスクトップ変更時は boot + 再起動）
sudo nixos-rebuild switch --flake .#o25l
sudo nixos-rebuild boot --flake .#o25l

# 適用世代の確認
nixos-rebuild list-generations | head -n 5
readlink -f /run/current-system
```

### `switch` と `boot` の使い分け

| 変更内容 | 適用方法 |
|---|---|
| パッケージ、Home Manager 設定、一般サービス・timer、`nix.settings` | `nixos-rebuild switch` |
| `extraGroups`、セッション環境変数（`pam_env`） | `nixos-rebuild switch` + 再ログイン |
| カーネル、initrd、Secure Boot、NVIDIA、LUKS / マウント、GDM / GNOME | `nixos-rebuild boot` + 再起動 |

### 手元検証・新規導入

```bash
# ホスト構成の QEMU VM 起動（状態は .work/vm/ に保存）
nix run .#vm-e14

# ユーザ環境（CLI 部分）の OCI コンテナ検証
nix build .#container-home && ./result | docker load
docker run --rm -it nixos-config-home:latest

# 新規ホスト導入前の作業シェル（agy / claude / codex / google-chrome / vim）
nix --extra-experimental-features 'nix-command flakes' develop .#bootstrap
```

詳細は [docs/vm.md](docs/vm.md) および [docs/setup.md](docs/setup.md) を参照する。

## ホスト

| ホスト | 機種 | 構成の特徴 |
|---|---|---|
| `o25l` | HP OMEN 25L（RTX 2070 SUPER） | Secure Boot + TPM2、NVIDIA、データ盤（`/scratch`, `/archive`）、ゲーム環境（Flatpak Steam・WiVRn） |
| `e14` | ThinkPad E14 Gen 5 | Secure Boot + TPM2、Goodix 指紋認証、電源管理 |
| `agentbox-x86-64-pc` | 汎用 UEFI 機（小型 PC） | エージェント常駐用、画面なし、リモート導入、Secure Boot + TPM2 |
| `agentbox-aarch64-rpi5` | Raspberry Pi 5 | エージェント常駐用、画面なし、リモート導入、起動ごとに initrd の SSH で LUKS を解除 |
| `agentbox-x86-64-gce` | GCE インスタンス（e2-micro） | エージェント常駐用、カスタムイメージ導入、公開鍵専用 SSH（メタデータ鍵配布・ゲストエージェントなし） |

## ディレクトリ概要

| パス | 役割 |
|---|---|
| `flake.nix` / `flake.lock` | Flake 入力の rev 固定、`nixosConfigurations`・`devShells`・`checks`・`apps` の定義 |
| `hosts/<host>/` | ホスト固有のモジュール選択（`imports`）、`hostName`、LUKS / マウント、`hardware-configuration.nix` |
| `modules/nixos/` | OS モジュール群（`base`・`telemetry`・`desktop/gnome`・`gaming`・`japanese`・`nvidia`・`secureboot`・`ssh`・`virtualisation`・`vm-variant`・`installer`・`remote-host`・`gce`） |
| `modules/common/` | NixOS / Home Manager 共通定義（`telemetry.nix`・`ssh-keys.nix`） |
| `modules/disko/` | リモート導入するホストのディスク構成（LUKS2 + btrfs） |
| `home/user.nix` | Home Manager ルート構成（Git / `gh` / SSH クライアント、GNOME `dconf`・拡張） |
| `modules/home/` | ユーザ領域モジュール（`agents/`・`cli.nix`・`mozc/`・`orca/`・用途別 `stacks/`） |
| `pkgs/` | SRI digest 固定の公式バイナリパッケージ群 |
| `container/` | Home Manager 環境を検証する OCI イメージ定義 |
| `pkgs/provision/` | リモート導入（`nix run .#provision`）と起動時の LUKS 解除（`nix run .#unlock`） |
| `tests/e2e.nix` | QEMU 2 VM による E2E テスト |
| `tests/provision/` | リモート導入の VM 通し検証（`nix run .#test-provision`） |
| `tests/gce/` | GCE 用イメージの VM 起動検証（`nix run .#test-gce-image`） |
| `.github/workflows/` | CI（`check.yml`: 構成評価・lint・gitleaks、`e2e.yml`: VM E2E テスト） |
| `docs/` | アーキテクチャ仕様・各種手順書 |

## ドキュメント

- [docs/index.md](docs/index.md) — アーキテクチャ・モジュール仕様・セキュリティ設計・流用ガイド（GitHub Pages: `https://sabas0ba.github.io/nixos-config/`）
- [docs/setup.md](docs/setup.md) — 新規ホスト導入・ディスク初期化・Secure Boot / TPM2・オンデマンド SSH / RDP
- [docs/remote-setup.md](docs/remote-setup.md) — 画面を接続しない機器（`agentbox-*`）へのリモート導入と起動時の LUKS 解除
- [docs/gce.md](docs/gce.md) — GCE の VM（`agentbox-x86-64-gce`）への導入と更新
- [docs/gaming.md](docs/gaming.md) — Flatpak による Steam・VRChat・WiVRn の隔離構成と運用
- [docs/vm.md](docs/vm.md) — VM・コンテナによる手元検証の手順と再現範囲
- [AGENTS.md](AGENTS.md) — coding agent 向けの作業規約

## 基本方針

- Flake input・GitHub Actions・外部配布物はすべて revision または digest で固定する。
- 秘密情報をリポジトリに含めない。全リポジトリ共通のグローバル `pre-commit` hook で `gitleaks git --staged` を実行する。
- 認証情報は平文ファイルを避け、OS keyring（Secret Service）と SSH 鍵へ分離する。
- `hardware-configuration.nix` は `nixos-generate-config` の生成物と比較できるよう整形・静的解析の対象外とする。

## ライセンス

[Apache License 2.0](LICENSE)
