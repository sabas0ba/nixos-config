# VM・コンテナによる手元検証

実機へ `nixos-rebuild` する前に、構成を手元で起動して検証するための手順である。

| 手段 | 対象 | コマンド | 用途 |
|---|---|---|---|
| ホスト VM | `nixosConfigurations.<host>` 全体 | `nix run .#vm-<host>` | GNOME・systemd ユニット・Home Manager を含むホスト構成を起動して確認する |
| ホスト VM スクリーンショット | `nixosConfigurations.<host>` 全体 | `nix run .#vm-screenshot -- <host> [output.png]` | 稼働中のホスト VM、または単発ヘッドレス起動したホスト VM からデスクトップ画面を PNG 保存する |
| ユーザ環境コンテナ | `home/user.nix`（CLI 部分） | `nix build .#container-home` | シェル・git・agent 設定などユーザ環境の差分を短時間で確認する |
| E2E テスト | `tests/e2e.nix` | `nix build .#vm-e2e` | オンデマンド SSH・FW・mDNS・telemetry ポリシー等を自動テストで回帰確認する |
| デスクトップ E2E テスト | `tests/desktop-e2e.nix` | `nix build .#vm-desktop-e2e` | GNOME Shell・拡張機能・`dconf` 設定の有効化を自動検証し、`./result/desktop.png` に画面を保存する |
| リモート導入の通し検証 | `pkgs/provision`・`hosts/agentbox-x86-64-pc` | `nix run .#test-provision` | 起動媒体からの導入、Secure Boot 鍵登録、TPM2 による LUKS 自動解除、`unlock` による解除を VM で確認する（[remote-setup.md](remote-setup.md#vm-での検証)） |
| GCE 用イメージの起動検証 | `hosts/agentbox-x86-64-gce`・`modules/nixos/gce.nix` | `nix run .#test-gce-image` | 1 GiB メモリの VM で起動し、SSH、ルートの拡張、スワップ、`--target-host` による更新と再起動を確認する（[gce.md](gce.md#vm-での検証)） |
| リモート導入の通し検証（aarch64） | `pkgs/provision`・`hosts/agentbox-aarch64-vm` | `nix run .#test-provision -- agentbox-aarch64-vm` | `agentbox-aarch64-rpi5` と共通の構成を aarch64 の VM に導入し、initrd の SSH と `unlock` による解除を確認する。aarch64 のビルド環境が必要 |

## ホスト VM

```bash
nix run .#vm-e14
nix run .#vm-gmp2
nix run .#vm-o25l
```

### 仕様

| 項目 | 内容 |
|---|---|
| 仕組み | `modules/nixos/vm-variant.nix`（`virtualisation.vmVariant`）により生成。実機向けの `system.build.toplevel` には影響しない |
| 状態の保存先 | 以下の優先順で `.qcow2` に永続化（初期化はファイル削除）:<br>1. 環境変数 `NIX_DISK_IMAGE`<br>2. リポジトリ内実行時は `<repo>/.work/vm/<host>.qcow2`<br>3. それ以外は `${XDG_STATE_HOME:-~/.local/state}/nixos-config/vm/<host>.qcow2` |
| ビルド・実行 | `/nix/store` はホストと共有。KVM 非対応環境では TCG で起動（GNOME 表示まで数分）。引数は QEMU へそのまま渡り、`QEMU_OPTS` で追加可能 |
| ログイン・権限 | 主ユーザ `user` で GNOME とシリアルコンソールに自動ログイン。初回起動ウィザード（`gnome-initial-setup`）は抑止。VM に限り `wheel` の `sudo` はパスワード不要 |
| QMP ソケット | 状態ディスクと同じディレクトリに `<host>.qmp`（`VM_QMP_SOCKET` で上書き可）を作成。`vm-screenshot` 等からの画面撮影に使用 |
| SSH 転送 | ゲストの TCP 22 をホストの `127.0.0.1:2222` へ転送。VM 内で `sudo systemctl start sshd` 実行後、`ssh -p 2222 user@127.0.0.1` で接続（`modules/common/ssh-keys.nix` の公開鍵） |

### スクリーンショットの取得

ホスト VM の画面撮影と、自動テストによるデスクトップ画面撮影の 2 通りを用意している。

```bash
# 1. ホスト構成（e14 / gmp2 / o25l）の画面を撮影（省略時は .work/vm/<host>.png に保存）
nix run .#vm-screenshot -- o25l

# 2. デスクトップ E2E テストを実行し、拡張・dconf の検証と ./result/desktop.png の出力を行う
nix build -L .#vm-desktop-e2e
```

- `vm-screenshot` は `.work/vm/<host>.qmp` がすでに応答する場合は稼働中の `vm-<host>` の現在画面をそのまま保存する。未起動の場合は `.work/vm/` 配下に一時ディスク（終了時に自動削除、ゲストの外部通信は遮断）を作成してヘッドレス起動し、GNOME Shell と拡張機能の有効化完了を確認後、Overview を閉じた通常デスクトップ画面を撮影して VM を終了する。
- `vm-desktop-e2e` は大型 GUI アプリ群（`stacks.*`）を除外した最小デスクトップ構成を `nixosTest` で起動し、`dash-to-dock`・`system-monitor`・`tiling-assistant` の `ACTIVE` 状態と `dconf` 設定値を検証したうえで `$out/desktop.png` を出力する。

### VM で再現しないもの

以下はハードウェア依存のため実機でのみ確認できる。

- Secure Boot（Lanzaboote）と TPM2 による LUKS 自動解除（ブートローダ非経由・LUKS なし。手順は [setup.md](setup.md)）
- NVIDIA ドライバ（`qemu-vm` モジュールが `modesetting` に置換）
- データ用ディスク（o25l の `/scratch`・`/archive` は `crypttab` 無効）
- 指紋認証・VR 機器等の実デバイス

## ユーザ環境コンテナ

```bash
nix build .#container-home
./result | docker load
docker run --rm -it nixos-config-home:latest
```

### 仕様

| 項目 | 内容 |
|---|---|
| 仕組み | `container/image.nix`・`container/home.nix` により `pkgs.dockerTools.streamLayeredImage` で固定済み nixpkgs から生成（ベースイメージ取得なし） |
| 起動挙動 | 初回起動時に一般ユーザ `user`（uid 1000）で Home Manager activation を実行し `bash -l` を起動（`docker start` 再利用時は activation を省略） |
| ユーザ指定 | エントリポイントは root で `/nix/store` 所有者を調整後に uid 1000 へ切替。`docker run --user` は非想定 |
| 差分反映 | コミット前でも `git add` 後に再ビルドすれば反映される |

### コンテナで再現しないもの

- `stacks.*`（GUI アプリ群）は無効化（確認はホスト VM を使用）
- GNOME `dconf` 設定（D-Bus セッションがないため未書き込み）
- NixOS 側の設定（`/etc/nixos-config-rev`、systemd ユニット、`/etc/codex/config.toml` 等。プロンプトの `[sys:…]` も非表示）
