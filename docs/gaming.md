# ゲーム環境（Steam・VRChat・WiVRn）

`modules/nixos/gaming.nix` による Steam・VRChat・WiVRn の構成と運用手順を記す。現在は o25l のみが imports する。

## 方針

ゲームは専用ユーザ（既定 `gamer`）の GNOME セッションでのみ実行する。目的は次の 2 点である。

- 個人データの保護: ゲームおよびユーザ生成コンテンツ（VRChat のワールド・アバター等）から、主ユーザのホーム（SSH 鍵、ブラウザプロファイル、リポジトリ）を読めないようにする。
- 環境汚染の防止: Steam 本体の自己更新とランタイムを専用ユーザのホームに、Proton prefix とセーブデータをライブラリディレクトリに閉じ込める。

専用ユーザには home-manager を適用しない。ホームは破棄・再作成できる領域として扱う。

### 分離されるもの・共有されるもの

| 対象 | 扱い |
| --- | --- |
| 主ユーザのホーム | `homeMode = "700"`（NixOS 既定）により読めない |
| 特権グループ | `gamer` は `wheel`・`networkmanager`・`kvm` 等に属さない |
| 入力デバイス・PipeWire・クリップボード・XWayland | セッション単位で分離される |
| WiVRn サーバ | `gamer` のセッションでのみ起動する（`ConditionUser`） |
| ネットワーク・`/tmp`・system D-Bus・`/nix/store` | 共有される（読み取りが主） |

カーネルを共有するため、VM と同等の隔離ではない。これ以上の隔離が必要な場合は GPU パススルー VM を別途検討する。

## 構成要素

| 要素 | 内容 |
| --- | --- |
| `programs.steam` | Steam（FHS 環境）。32 bit グラフィックスライブラリは同モジュールが有効化する |
| `pkgs/proton-rtsp.nix` | VRChat の動画プレーヤ（AVPro）向けに Media Foundation 修正を含む Proton 派生版。`extraCompatPackages` で導入する |
| `programs.gamescope` | ゲームを入れ子コンポジタ内で実行する用途 |
| `services.wivrn` | スタンドアロン VR ヘッドセット（Pico 4 等）への OpenXR 無線ストリーミング。TCP/UDP 9757 を開放する |
| `gaming.libraryDir` | 専用ユーザのみが読み書きできるライブラリの配置先。o25l では `/scratch/steam` |
| WayVR | 旧 WlxOverlay-S。VR 内のデスクトップ表示と playspace mover（space drag・space rotate）。専用ユーザにのみ導入する |

### オプション

| オプション | 既定値 | 説明 |
| --- | --- | --- |
| `gaming.user` | `"gamer"` | 専用ユーザ名 |
| `gaming.libraryDir` | `null` | ライブラリの配置先。マウント完了後に `0700` で作成する |
| `gaming.wivrnNvenc` | `false` | WiVRn を CUDA（NVENC）対応でビルドする。既定の Vulkan Video エンコーダで不足する場合のみ有効にする。CUDA は unfree のためソースビルドとなる |

## 初回導入

1. 構成を適用する。デスクトップ関連の変更を含むため `boot` と再起動を使う。

   ```bash
   sudo nixos-rebuild boot --flake .#o25l
   ```

2. 専用ユーザのパスワードを設定する（リポジトリには置かない）。

   ```bash
   sudo passwd gamer
   ```

3. `gamer` が `/scratch/steam` へ到達できることを確認する。`/scratch` 自体に他ユーザの実行権（`x`）が無い場合は到達できない。

   ```bash
   ls -ld /scratch /scratch/steam
   systemctl status gaming-library.service
   ```

4. GDM のユーザ切り替えで `gamer` にログインし、Steam を起動してログインする。

5. Steam の設定 → ストレージで `/scratch/steam` をライブラリとして追加し、既定に設定する。

## VRChat

1. ライブラリへ VRChat をインストールする。
2. VRChat のプロパティ → 互換性で「Steam Play 互換ツールの使用を強制する」を有効にし、`proton-rtsp-…` を選択する。Proton Experimental は動画プレーヤが動作しない事例があるため使用しない。
3. VR で起動する場合は、起動オプションに次を設定する。

   ```text
   PRESSURE_VESSEL_FILESYSTEMS_RW=$XDG_RUNTIME_DIR/wivrn/comp_ipc %command%
   ```

### 既知の事象

- 起動時に Easy Anti-Cheat のエラーが出る場合は、VRChat の Proton prefix（`<ライブラリ>/steamapps/compatdata/438100`）を退避し、Steam に再生成させる。
- Unity の Build & Test はローカルの VRChat クライアントを起動するため、開発用ユーザと `gamer` の分離とは両立しない。アップロード後に `gamer` 側で確認する運用とする。

## WiVRn（Pico 4）

1. ヘッドセットに WiVRn クライアントを導入する。クライアントとサーバは同じ版を使う（サーバの版は `wivrn-server --version` で確認する）。
2. `gamer` でログインすると `wivrn.service`（ユーザサービス）が起動する。状態は次で確認する。

   ```bash
   systemctl --user status wivrn.service
   ```

3. ヘッドセットのクライアントで、avahi により公開された o25l を選択して接続する。
4. WayVR を使う場合は、クライアントのアプリ一覧から WayVR を選択する。space drag・space rotate の割り当ては WayVR Dashboard → Settings → Controls で変更する。
5. エンコーダは既定で Vulkan Video を使う。画質・遅延に問題がある場合は、ホスト側で `gaming.wivrnNvenc = true;` を設定し、NVENC 対応版をビルドする。

ポート 9757 は全インタフェースで開放される。信頼できない LAN に接続する場合は、ホスト側で `services.wivrn.openFirewall = false;` を設定する。

## 環境の初期化

Steam クライアントの状態（ログイン情報、ランタイム、設定）を作り直す場合は、`gamer` をログアウトした状態でホームを再作成する。ホームはシステムの activation 時にのみ作成されるため、手動で作り直す。

```bash
sudo rm -rf /home/gamer
sudo install -d -m 0700 -o gamer -g users /home/gamer
```

ライブラリ（`/scratch/steam`）は残るため、ゲームの再ダウンロードは不要である。Proton prefix（セーブデータを含む）はライブラリ側の `steamapps/compatdata/<appid>` にあるため、ゲーム単位で作り直す場合はそのディレクトリを削除する。

## Proton-RTSP の更新

1. [GitHub Releases](https://github.com/SpookySkeletons/proton-rtsp/releases) で、公開後 7 日以上経過した安定版を確認する。
2. 対象 asset の SHA256 を GitHub API の `digest` で取得し、SRI 形式へ変換する。

   ```bash
   gh api repos/SpookySkeletons/proton-rtsp/releases/tags/proton-rtsp-<version> \
     --jq '.assets[] | select(.name | endswith(".tar.gz")) | .digest'
   nix hash convert --hash-algo sha256 --to sri <16 進表記>
   ```

3. `pkgs/proton-rtsp.nix` の `version` と `hash` を更新し、`nix flake check` を通す。
4. 適用後、Steam の VRChat 互換性設定で新しい版を選び直す（版ごとに表示名が変わる）。
