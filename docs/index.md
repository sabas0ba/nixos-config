# nixos-config Architecture & Specification

[![Check](https://github.com/sabas0ba/nixos-config/actions/workflows/check.yml/badge.svg)](https://github.com/sabas0ba/nixos-config/actions/workflows/check.yml)

複数ホストの NixOS 環境を Flakes と Home Manager で宣言的に管理する構成の仕様書である。ディレクトリ構成・モジュール境界・オプション仕様・セキュリティ設計・流用手順をまとめる。

| ドキュメント | 内容 |
|---|---|
| [setup.md](setup.md) | 新規ホスト導入・データディスク初期化・Secure Boot / TPM2 導入および復旧・オンデマンド SSH / RDP |
| [gaming.md](gaming.md) | Flatpak によるゲーム環境（Steam・VRChat・WiVRn）の隔離仕様と運用手順 |
| [remote-setup.md](remote-setup.md) | 画面を接続しない機器（x86_64 小型 PC・Raspberry Pi 5）へのリモート導入と起動時の LUKS 解除 |
| [gce.md](gce.md) | GCE の VM（`agentbox-x86-64-gce`）への導入と更新 |
| [yubikey-vault.md](yubikey-vault.md) | YubiKey（`age-plugin-yubikey`）による任意データ・SOPS ファイルの暗号化・復旧・鍵ローテーション |
| [vm.md](vm.md) | 実機適用前のホスト VM・ユーザ環境コンテナによる手元検証 |

## 全体アーキテクチャ

![nixos-config Architecture](assets/architecture.svg)

`flake.nix` を単一の入口とし、全入力（`nixpkgs`・`home-manager`・`lanzaboote`・`disko`・`nixos-raspberrypi`）を `flake.lock` の commit SHA で固定したうえで、`mkHost`（デスクトップ）・`mkAgentHost`（画面を接続しない x86_64 機）・`mkPiHost`（Raspberry Pi 5）関数から各ホストの `nixosConfigurations.<host>` を生成する。

### OS 層と評価ターゲット

```mermaid
flowchart TB
  subgraph Inputs["Flake Inputs（rev 固定）"]
    nixpkgs["nixpkgs (nixos-26.05)"]
    hm["home-manager (release-26.05)"]
    lanzaboote["lanzaboote (v1.1.0)"]
    hm -.->|follows| nixpkgs
    lanzaboote -.->|follows| nixpkgs
  end

  flake["flake.nix"]
  Inputs --> flake

  subgraph Targets["評価ターゲット"]
    o25l["nixosConfigurations.o25l"]
    e14["nixosConfigurations.e14"]
    gmp2["nixosConfigurations.gmp2"]
    minimal["checks.eval-minimal"]
    vme2e["packages.vm-e2e"]
    devshell["devShells.default / bootstrap"]
  end

  flake --> o25l & e14 & gmp2 & minimal & vme2e & devshell

  subgraph NixOSMods["modules/nixos/（lib.mkDefault ベース）"]
    base["base.nix (+ telemetry.nix)"]
    ssh["ssh.nix"]
    ts["tailscale.nix"]
    desktop["desktop/gnome.nix"]
    jp["japanese.nix"]
    sb["secureboot.nix"]
    virt["virtualisation.nix"]
    nv["nvidia.nix"]
    gaming["gaming.nix"]
  end

  o25l --> base & ssh & ts & desktop & jp & sb & virt & nv & gaming
  e14 --> base & ssh & ts & desktop & jp & sb & virt
  gmp2 --> base & ssh & ts & desktop & jp & sb & virt
  minimal --> base & ssh & ts
  vme2e --> base & ssh & ts

  ssot["modules/common/telemetry.nix (SSOT)"]
  ssot -.-> base & devshell
```

### Home Manager とソフトウェアスタック

```mermaid
flowchart LR
  user["home/user.nix"]

  subgraph Core["基盤モジュール"]
    agents["modules/home/agents/"]
    cli["modules/home/cli.nix"]
    mozc["modules/home/mozc/"]
    orcaCfg["modules/home/orca/"]
  end

  subgraph Stacks["modules/home/stacks/（個別切替可）"]
    browser["browser.nix"]
    comm["communication.nix"]
    dev["dev.nix"]
    remote["remote.nix"]
    p3d["3dp.nix"]
    vrcdev["vrcdev.nix"]
    media["media.nix (既定無効)"]
  end

  pkgs["pkgs/*.nix（SRI digest 固定）"]

  user --> Core & Stacks
  cli & dev & p3d --> pkgs

  ssot["modules/common/telemetry.nix"]
  ssot -.-> agents
```

## ディレクトリ構成と責務

| パス | 責務 | 流用時の扱い |
|---|---|---|
| `flake.nix` / `flake.lock` | 入力の rev 固定、`mkHost`・`mkAgentHost`・`mkPiHost` によるホスト定義、`devShells`・`formatter`・`checks`・`apps` | ホスト追加時は `nixosConfigurations` へ 1 行追加する |
| `hosts/<host>/default.nix` | `modules/nixos/*` の `imports` 選択、`hostName`、`stateVersion`、LUKS / マウント、ホスト固有の上書き | ホストごとに作成する。モジュール本体はここに書かない |
| `hosts/<host>/hardware-configuration.nix` | `nixos-generate-config` の生成物（整形・静的解析の対象外） | 実機生成物をそのまま配置し、手動編集しない |
| `modules/common/telemetry.nix` | telemetry 無効化の環境変数一覧（SSOT） | NixOS 側と Home Manager 側の双方から参照する |
| `modules/common/ssh-keys.nix` | リモート接続用の公開鍵一覧 | 自身の公開鍵へ差し替える |
| `modules/common/yubikey-recipients.nix` | YubiKey PIV（`age-plugin-yubikey`）の公開鍵（recipient）一覧 | [yubikey-vault.md](yubikey-vault.md) を参照し自身の公開鍵を設定する |
| `pkgs/yk-vault/`・`tests/yk-vault/` | YubiKey による一括アーカイブ・単一ファイル・SOPS 暗号化/復旧 CLI（`yk-vault` / `nix run .#yk-vault`）と自動テスト | [yubikey-vault.md](yubikey-vault.md) を参照 |
| `pkgs/env-help/`・`tests/env-help/` | 本環境の独自コマンド・運用操作・Flake ターゲットの一覧表示 CLI（`env-help` / `nix run .#help`）と `apps` 同期テスト | そのまま流用可能 |
| `modules/disko/` | リモート導入ホストのディスク構成（disko） | 導入先ディスクは `agentDisk.device` で指定する |
| `modules/nixos/` | OS モジュール群（`base`・`telemetry`・`desktop/gnome`・`gaming`・`japanese`・`nvidia`・`secureboot`・`ssh`・`tailscale`・`virtualisation`・`vm-variant`・`remote-host`・`firmware-boot-partition`・`gce`・`installer`） | 共通設定は `lib.mkDefault` で記述し、ホスト固有値を入れない |
| `home/user.nix` | Home Manager ルート構成（Git / `gh` / SSH クライアント、グローバル `pre-commit` hook、GNOME `dconf`・拡張） | ユーザ名・Git identity・デスクトップ設定を自身の環境へ差し替える |
| `modules/home/` | ユーザ領域モジュール（`agents/`・`cli.nix`・`mozc/`・`orca/`・`stacks/`） | `stacks.*` オプションで用途別に有効・無効を切り替える |
| `pkgs/*.nix` | nixpkgs 未収録または収録版が古い公式配布物の SRI digest 固定パッケージ | 不要なアプリは削除し、追加時は公式配布物＋digest 固定とする |
| `container/` | Home Manager 環境（CLI 部分）を検証する OCI イメージ定義 | そのまま流用可能 |
| `tests/e2e.nix` | QEMU 2 VM による E2E テスト（オンデマンド SSH・FW・mDNS・telemetry ポリシー等） | そのまま流用可能 |
| `pkgs/provision/`・`tests/provision/` | リモート導入（`nix run .#provision`・`.#unlock`）と、その VM 通し検証（`nix run .#test-provision`） | [remote-setup.md](remote-setup.md) を参照 |
| `modules/nixos/gce.nix`・`tests/gce/` | GCE 向け設定と取り込み用イメージ（`nix build .#gce-image`）、VM での起動検証（`nix run .#test-gce-image`） | [gce.md](gce.md) を参照 |
| `.github/workflows/` | CI（`check.yml`: 構成評価・lint・gitleaks、`e2e.yml`: VM E2E テスト） | そのまま流用可能 |

## 設計仕様

### 1. ホスト合成と上書きの境界

- `hosts/<host>/default.nix` は有効化するモジュールの `imports` 選択とホスト固有値の上書きに留める。
- `modules/nixos/*` の既定値は `lib.mkDefault` で宣言し、ホスト側から上書き可能とする（例: `virtualisation.spiceUSBRedirection.enable = true;`）。
- `modules/nixos/desktop/gnome.nix` はデスクトップ環境の差し替え単位として分離している。
- ユーザ構成は `home/user.nix` に集約し、非 NixOS 環境向けに `homeConfigurations` を追加しやすい構造を保つ。

### 2. 主要オプション

#### ソフトウェアスタック（Home Manager）

| オプション | 既定値 | 主な内容 |
|---|---|---|
| `stacks.browser.enable` | `true` | Google Chrome |
| `stacks.communication.enable` | `true` | Discord |
| `stacks.dev.enable` | `true` | VS Code、Antigravity（app / CLI / IDE）、Claude（Desktop / Code）、Orca |
| `stacks.remote.enable` | `true` | SSH / RDP / rsync / sshfs 関連 |
| `stacks.printing3d.enable` | `true` | Bambu Studio |
| `stacks.vrcdev.enable` | `true` | Unity Hub、ALCOM |
| `stacks.media.enable` | `false` | Spotify |

ゲーム環境オプション（`gaming.*`）は [gaming.md](gaming.md) を参照する。

#### Telemetry 除外オプション（NixOS）

| オプション | 既定値 | 説明 |
|---|---|---|
| `telemetry.excludeVariables` | `[ ]` | `pam_env`（`environment.sessionVariables`）から除外する変数名のリスト。`modules/common/telemetry.nix` のキーに型で限定される |

`pam_env` にはユーザ単位の除外機能が無い。Claude Code の Remote Control を常用するホストでは、feature flag 評価を止めないよう `telemetry.excludeVariables = [ "DISABLE_TELEMETRY" "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC" ];` を指定する。

### 3. Telemetry 無効化（SSOT）

`modules/common/telemetry.nix` を単一情報源とし、以下の経路で展開する。

| 経路 | 定義元 | 適用対象・挙動 |
|---|---|---|
| `environment.sessionVariables`（`pam_env`） | `modules/nixos/telemetry.nix` | GUI アプリ・`systemd --user`・home-manager 非適用ユーザを含む全セッションへ反映 |
| `/etc/codex/config.toml` | `modules/nixos/base.nix` | Codex CLI 向けのシステム共通設定 |
| `home.sessionVariables` / `~/.claude/settings.json` | `modules/home/agents/default.nix` | シェルおよび Claude Code 向け（非 NixOS `homeConfigurations` 互換も兼ねる） |
| `/etc/vscode/policy.json` | `modules/nixos/telemetry.nix` | VS Code の管理ポリシー（`TelemetryLevel = "off"`, `EnableFeedback = false`） |
| `/etc/opt/chrome/policies/managed/extra.json` | `modules/nixos/telemetry.nix` | Chrome の管理ポリシー（`MetricsReportingEnabled` 等を `false`） |
| `/etc/orca/managed-policy.json` + 起動 wrapper | `modules/nixos/telemetry.nix` / `pkgs/orca.nix` | Orca の管理ポリシー（`disableTelemetry = true`、`mode = "0644"` の実ファイル）および wrapper での `DO_NOT_TRACK`・`ORCA_TELEMETRY_DISABLED` 強制 |

### 4. 宣言的バイナリ・初期設定

- **Mozc（`modules/home/mozc/`）**: `config.textproto` をテキストで管理し、ビルド時に `pkgs.protobuf` と `ibus-engines.mozc` の `config.proto` から `~/.config/mozc/config1.db` を決定論的に生成する。
- **Orca 初期設定（`modules/home/orca/default.nix`）**:
  - Orca は設定を `~/.config/orca/profiles/local-default/profile-state.db`（SQLite）に保存し起動中に書き換えるため、Nix で直接固定できない。
  - プロファイル未作成時に限り、home-manager の activation で `orca-data.json`（mode `0600`）を一度だけ配置し、Orca 初回起動時の移行処理で取り込ませる。以後は Orca 側で管理し再配置しない。
  - 初期設定内容: 新規エージェントをターミナル表示、利用状況送信へ不同意、TUI エージェントを `claude`・`codex`・`antigravity`（`agy`）に限定、承認なし実行（`full-access`）を既定にしない、共有・モバイル連携・bot・リモート接続・アカウント切替・Antigravity サーバ自動更新を無効化。
  - 注意: この移行経路は公開仕様ではないため、Orca の版を上げる際は隔離した `HOME` で起動して反映を確認する。

### 5. 検証・サプライチェーン・セキュリティ境界

![Verification and Security Pipeline](assets/verification-flow.svg)

| 層 | 仕組み | 意図 |
|---|---|---|
| 依存固定 | Flake input は rev 固定、GitHub Actions は commit SHA 固定、`pkgs/*.nix` は SRI digest 固定 | ブランチ追従やタグ書き換えによる非再現ビルド・混入を防ぐ |
| ローカル検証 | `nix flake check`（構成評価・`nixfmt`・`statix`・`deadnix`・`gitleaks dir`） | `devShells.default` と同じ固定済みツール集合を使い、ローカルと CI の差を無くす |
| コミット保護 | Home Manager で `~/.config/git/hooks/pre-commit` を生成し `core.hooksPath` へ設定 | 全リポジトリで `gitleaks git --staged` を強制する（各リポジトリ固有の `pre-commit` も連鎖実行） |
| CI | `.github/workflows/check.yml` で公式 Nix tarball を SHA256 検証して導入 | サードパーティ Action を排除し、`nix flake check` と全履歴 `gitleaks git` を実行する |
| 起動・暗号化 | Lanzaboote（Secure Boot 署名済み UKI）+ `systemd` initrd + TPM2（PCR 7） | 起動経路の改ざん検知と LUKS2 ディスクの自動復号を両立する |
| 権限最小化 | `docker` / `libvirtd` 特権グループ不付与、`qemu.runAsRoot = false`、`spiceUSBRedirection` 既定無効 | root 相当権限の常時付与を避け、rootless Podman・`sudo docker`・`qemu:///session` を基本とする |
| 認証情報分離 | `gh`・`codex` は OS keyring（Secret Service）へ保存、Git 認証は SSH 鍵へ分離 | 平文トークンをリポジトリやホームディレクトリへ残さない |

## 流用・ホスト追加手順

1. **ホストを追加する**:
   - 対象マシンで `nixos-generate-config` を実行し、`hosts/<new-host>/hardware-configuration.nix` を配置する。
   - `hosts/o25l/default.nix` を参考に `hosts/<new-host>/default.nix` を作成し、必要な `modules/nixos/*`、`networking.hostName`、ファイルシステム構成を記述する。
   - `flake.nix` の `nixosConfigurations` へ `<new-host> = mkHost "<new-host>";` を追加する。
2. **個人設定を差し替える（フォーク時）**:
   - `home/user.nix` の `programs.git.settings.user`、`home.packages`、`dconf.settings` を調整する。
   - `modules/home/agents/` 配下の運用規約ファイルを必要に応じて置き換える。
   - `modules/nixos/base.nix` のユーザ名（既定 `user`）を変更する場合は、`flake.nix` の `home-manager.users.<name>` および `modules/nixos/virtualisation.nix` の対象ユーザも揃える。
3. **検証して適用する**:

```bash
git add .
nix flake check
sudo nixos-rebuild boot --flake .#<new-host>
```
