# nixos-config Architecture & Reuse Guide

[![Check](https://github.com/sabas0ba/nixos-config/actions/workflows/check.yml/badge.svg)](https://github.com/sabas0ba/nixos-config/actions/workflows/check.yml)

複数ホストの NixOS 環境を Flakes と Home Manager で宣言的に管理する構成の仕様書である。本ページはディレクトリ構成・モジュール境界・検証とセキュリティ設計をまとめ、本リポジトリの構成を流用・派生する際の参照先として提供する。

- 実機構築・ディスク初期化・Secure Boot / TPM2 の導入および復旧手順は [セットアップ・復旧手順](setup.md) を参照する。
- 専用ユーザによるゲーム環境（Steam・VRChat・WiVRn）の隔離方針と運用手順は [ゲーム環境](gaming.md) を参照する。
- 実機へ適用する前に VM・コンテナで構成を起動して確かめる手順は [VM・コンテナによる手元検証](vm.md) を参照する。

## 全体アーキテクチャ

![nixos-config Architecture](assets/architecture.svg)

`flake.nix` を単一の入口とし、全入力（`nixpkgs`・`home-manager`・`lanzaboote`）を commit SHA で固定した上で、`mkHost` 関数から各ホストの `nixosConfigurations.<host>` を生成する。

### モジュール依存関係（Flake・ホスト・OS 層）

```mermaid
flowchart TB
  subgraph Inputs["Flake Inputs（flake.lock で rev 固定）"]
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
    minimal["checks.eval-minimal (最小ヘッドレス検証)"]
    vme2e["packages.vm-e2e (tests/e2e.nix)"]
    devshell["devShells.default / bootstrap (.envrc)"]
  end

  flake --> o25l
  flake --> e14
  flake --> minimal
  flake --> vme2e
  flake --> devshell

  subgraph NixOSMods["modules/nixos/（lib.mkDefault ベース）"]
    base["base.nix"]
    ssh["ssh.nix (オンデマンド sshd + 動的 FW)"]
    desktop["desktop/gnome.nix"]
    jp["japanese.nix"]
    sb["secureboot.nix (Lanzaboote + TPM2)"]
    virt["virtualisation.nix"]
    nv["nvidia.nix"]
    gaming["gaming.nix (Steam / WiVRn, 専用ユーザ)"]
  end

  o25l --> base & ssh & desktop & jp & sb & virt & nv & gaming
  e14 --> base & ssh & desktop & jp & sb & virt
  minimal --> base & ssh
  vme2e --> base & ssh

  ssot["modules/common/telemetry.nix (SSOT)"]
  ssot -.-> base
  ssot -.-> devshell
```

### Home Manager とソフトウェアスタックの依存関係

```mermaid
flowchart LR
  user["home/user.nix (Git / gh / SSH / GNOME dconf)"]

  subgraph Core["基盤モジュール"]
    agents["modules/home/agents/ (共通規約・deny 設定)"]
    cli["modules/home/cli.nix (bash / vim / tmux / direnv / openssl)"]
    mozc["modules/home/mozc/ (textproto -> config1.db)"]
  end

  subgraph Stacks["modules/home/stacks/（ホスト別に有効・無効を切替可）"]
    browser["browser.nix (stacks.browser.enable)"]
    comm["communication.nix (stacks.communication.enable)"]
    dev["dev.nix (stacks.dev.enable)"]
    remote["remote.nix (stacks.remote.enable)"]
    p3d["3dp.nix (stacks.printing3d.enable)"]
    vrcdev["vrcdev.nix (stacks.vrcdev.enable)"]
    media["media.nix (stacks.media.enable, 既定無効)"]
  end

  subgraph PinnedPkgs["pkgs/*.nix（SRI digest 固定）"]
    starship["pkgs/starship.nix (v1.28.0)"]
    agapp["pkgs/antigravity.nix (v2.38.0)"]
    agy["pkgs/antigravity-cli.nix"]
    agide["pkgs/antigravity-ide.nix (v2.7.0)"]
    cdesk["pkgs/claude-desktop.nix"]
    ccode["pkgs/claude-code.nix"]
    orca["pkgs/orca.nix (v1.4.290)"]
    vscode["pkgs/vscode.nix (v1.147.0)"]
    bambu["pkgs/bambu-studio.nix (v02.09.01.70)"]
  end

  user --> Core
  user --> Stacks
  cli --> starship
  dev --> agapp & agy & agide & cdesk & ccode & orca & vscode
  p3d --> bambu

  ssot["modules/common/telemetry.nix"]
  ssot -.-> agents
```

## ディレクトリ構成と責務

| パス | 責務 | 流用時の扱い |
|---|---|---|
| `flake.nix` / `flake.lock` | 入力の rev 固定、`mkHost` によるホスト定義、`devShells`・`formatter`・`checks` の統一 | ホスト追加時は `nixosConfigurations` へ 1 行追加する |
| `hosts/<host>/default.nix` | 適用する `modules/nixos/*` の `imports` 選択、`hostName`、`stateVersion`、LUKS / マウント、ホスト固有の上書き | ホストごとに作成する。モジュール本体はここに書かない |
| `hosts/<host>/hardware-configuration.nix` | `nixos-generate-config` の生成物（整形・静的解析の対象外） | 実機生成物をそのまま配置し、手動編集しない |
| `modules/common/telemetry.nix` | telemetry・データ収集無効化の環境変数一覧（単一情報源） | NixOS 側と Home Manager 側の双方から参照する |
| `modules/nixos/` | 差し替え可能な OS モジュール群（`base`（`telemetry` を内包）・`desktop/gnome`・`gaming`・`japanese`・`nvidia`・`secureboot`・`ssh`・`virtualisation`） | 共通設定は `lib.mkDefault` で記述し、ホスト固有値を入れない |
| `home/user.nix` | Home Manager のルート構成（GNOME 拡張、Git / `gh` / SSH クライアント、グローバル `pre-commit` hook、GNOME `dconf`） | ユーザ名・Git identity・デスクトップ設定を自身の環境へ差し替える |
| `modules/home/` | ユーザ領域の機能モジュール（`agents/`・`cli.nix`・`mozc/`・`stacks/`） | `stacks/` 配下はホスト側で `stacks.{browser,communication,dev,remote,printing3d,vrcdev}.enable = false` で個別に外せ、既定無効の娯楽系は `stacks.media.enable = true` で追加できる |
| `pkgs/*.nix` | nixpkgs 未収録または収録版が古い公式配布物の SRI digest 固定パッケージ | 不要なアプリは削除し、追加時は公式配布物＋digest 固定とする |
| `.github/workflows/check.yml` | 検証 CI（公式 Nix tarball の SHA256 検証導入、`nix flake check`、`gitleaks git`） | そのまま流用可能 |
| `docs/` | 本ドキュメント（GitHub Pages 公開対象）および導入・復旧手順 | `_config.yml` の `title` 等を更新して公開する |

## 設計仕様

### 1. ホスト合成と上書きの境界

- `hosts/<host>/default.nix` は「どのモジュールを有効化するか」を選ぶ構成リストに留める。
- `modules/nixos/*` 側の既定値は `lib.mkDefault` で宣言し、特定ホストだけ設定を変える場合（例: `virtualisation.spiceUSBRedirection.enable = true;` や `networking.hostName`）はホストファイル側で上書きする。
- `modules/nixos/desktop/gnome.nix` はデスクトップ環境の差し替え単位として分離しており、別 DE / WM へ置き換える場合は `imports` を差し替えるだけで済む。
- ユーザ構成は `home/user.nix` に集約しており、非 NixOS 環境向けに `homeConfigurations` を追加しやすい構造を保つ。

### 2. 単一情報源（SSOT）と宣言的バイナリ設定

- **Telemetry 無効化**: `modules/common/telemetry.nix` を唯一の定義元とし、NixOS 側（`modules/nixos/telemetry.nix` の `environment.sessionVariables`、`modules/nixos/base.nix` の `/etc/codex/config.toml`）と Home Manager 側（`modules/home/agents/default.nix` の `home.sessionVariables`・`~/.claude/settings.json`）へ展開する。`environment.sessionVariables` は pam_env により GUI アプリ・systemd user service・home-manager を適用しないユーザにも届く。環境変数を参照しない VS Code と Google Chrome は、`modules/nixos/telemetry.nix` が配置する管理ポリシー（`/etc/vscode/policy.json`、`/etc/opt/chrome/policies/managed/extra.json`）で無効化する。Orca は環境変数（`DO_NOT_TRACK`、`ORCA_TELEMETRY_DISABLED`）を `pkgs/orca.nix` の起動 wrapper でも強制し、加えて `/etc/orca/managed-policy.json` の `disableTelemetry` で無効化する。pam_env にはユーザ単位の除外が無いため、Claude Code の Remote Control を常用するホストでは `telemetry.excludeVariables = [ "DISABLE_TELEMETRY" "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC" ];` でホスト単位に外す（この 2 つは Remote Control が依存する feature flag の評価も止める）。
- **Orca 初期設定**: Orca は設定を `~/.config/orca/profiles/local-default/profile-state.db`（SQLite）に保存し、起動中に書き換えるため Nix で固定できない。`modules/home/orca/default.nix` はプロファイルが未作成の場合に限り、home-manager の activation で `orca-data.json` を一度だけ配置し、Orca の初回起動時の移行処理で取り込ませる。内容は新規エージェントをターミナルで開く設定、利用状況送信への不同意、TUI エージェントを Claude Code・Codex・Antigravity（agy）に限定、承認なし実行（full-access）を既定にしない設定、共有・モバイル連携・bot・リモート接続の無効化である。以後の変更は Orca 側で行い、再配置はしない。この移行経路は Orca の公開仕様ではないため、版を上げる際は隔離した HOME で起動して値の反映を確認する。
- **Mozc 設定**: `modules/home/mozc/config.textproto` を人間が読めるテキスト形式で管理し、ビルド時に `pkgs.protobuf` と `ibus-engines.mozc` の `config.proto` から `~/.config/mozc/config1.db` を決定論的に生成する。

### 3. 検証・サプライチェーン・セキュリティ境界

![Verification and Security Pipeline](assets/verification-flow.svg)

| 層 | 仕組み | 意図 |
|---|---|---|
| 依存固定 | Flake input は rev 固定、GitHub Actions は commit SHA 固定、`pkgs/*.nix` は SRI digest 固定 | ブランチ追従やタグ書き換えによる非再現ビルド・混入を防ぐ |
| ローカル検証 | `nix flake check`（構成評価・`nixfmt`・`statix`・`deadnix`・`gitleaks dir`） | `devShells.default` と同じ固定済みツール集合を使い、ローカルと CI の差を無くす |
| コミット保護 | Home Manager で `~/.config/git/hooks/pre-commit` を生成し `core.hooksPath` へ設定 | 外部フック管理フレームワークに依存せず、全リポジトリで `gitleaks git --staged` を強制する（各リポジトリ固有の `pre-commit` も連鎖実行） |
| CI | `.github/workflows/check.yml` で公式 Nix tarball を SHA256 検証して導入 | サードパーティの Nix 導入 Action を排除し、`nix flake check` と全履歴 `gitleaks git` を実行する |
| 起動・暗号化 | Lanzaboote（Secure Boot 署名済み UKI）+ `systemd` initrd + TPM2（PCR 7） | 起動経路の改ざん検知と LUKS2 ディスクの自動復号を両立する |
| 権限最小化 | `docker` / `libvirtd` 特権グループ不付与、`qemu.runAsRoot = false`、`spiceUSBRedirection` 既定無効 | root 相当権限の常時付与を避け、rootless Podman・`sudo docker`・`qemu:///session` を基本とする |
| 認証情報分離 | `gh`・`codex` は OS keyring（Secret Service）へ保存し、Git 認証は SSH 鍵へ分離 | 平文トークンをリポジトリやホームディレクトリへ残さない |

## この構成を流用する手順

別マシンへ追加する場合、または本リポジトリをフォークして独自環境を作る場合に変更が必要な箇所は以下の通りである。

1. **ホストを追加する**:
   - 対象マシンで `nixos-generate-config` を実行し、`hosts/<new-host>/hardware-configuration.nix` を配置する。
   - `hosts/o25l/default.nix` を参考に `hosts/<new-host>/default.nix` を作成し、必要な `modules/nixos/*`（例: NVIDIA 非搭載機では `nvidia.nix` を外す）と `networking.hostName`・ファイルシステム構成を記述する。
   - `flake.nix` の `nixosConfigurations` へ `<new-host> = mkHost "<new-host>";` を追加する。
2. **個人設定を差し替える（フォーク時）**:
   - `home/user.nix` の `programs.git.settings.user`（`name` / `email`）・`home.packages`・`dconf.settings` を自身の環境に合わせて調整する。
   - `modules/home/agents/` 配下の運用規約ファイルを必要に応じて置き換える。
   - `modules/nixos/base.nix` のユーザ名（既定 `user`）を変更する場合は、`flake.nix` の `home-manager.users.<name>` および `modules/nixos/virtualisation.nix` の対象ユーザも揃える。
3. **検証して適用する**:
   ```bash
   git add .
   nix flake check
   sudo nixos-rebuild boot --flake .#<new-host>
   ```

