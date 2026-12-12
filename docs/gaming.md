# ゲーム環境（Steam・VRChat・WiVRn）

`modules/nixos/gaming.nix` による Steam・VRChat・WiVRn の構成仕様と運用手順をまとめる（現在は `o25l` のみ有効）。

## 隔離方針

ゲームは専用ユーザ（既定 `gamer`）の GNOME セッションでのみ実行し、個人データの保護（主ユーザのホーム読み取り遮断）と環境汚染の防止（Steam 本体・Proton prefix の閉じ込め）を図る。専用ユーザには Home Manager を適用せず、ホームは破棄・再作成可能な領域として扱う。

| 対象 | 扱い |
|---|---|
| 主ユーザのホーム | `homeMode = "700"`（NixOS 既定）により参照不可 |
| 特権グループ | `gamer` は `wheel`・`networkmanager`・`kvm` 等に非所属 |
| 入力デバイス・PipeWire・クリップボード・XWayland | セッション単位で分離 |
| WiVRn サーバ | `gamer` セッションでのみ起動（`ConditionUser`） |
| ネットワーク・`/tmp`・system D-Bus・`/nix/store` | 共有（読み取りが主） |

カーネルは共有するため VM と同等の隔離ではない。より強い隔離が必要な場合は GPU パススルー VM を検討する。

## 構成要素・オプション

| 要素 | 内容 |
|---|---|
| `programs.steam` | Steam（FHS 環境、32 bit グラフィックスライブラリ含む） |
| `pkgs/proton-rtsp.nix` | VRChat 動画プレーヤ（AVPro）向け Media Foundation 修正版 Proton（`extraCompatPackages`） |
| `programs.gamescope` | 入れ子コンポジタ実行用 |
| `services.wivrn` | スタンドアロン VR ヘッドセット向け OpenXR 無線ストリーミング（TCP/UDP 9757 開放） |
| `gaming.libraryDir` | 専用ユーザ専用のライブラリ配置先（o25l は `/scratch/steam`） |
| WayVR | 旧 WlxOverlay-S。VR 内デスクトップ表示と space drag / rotate（専用ユーザのみ導入） |

| オプション | 既定値 | 説明 |
|---|---|---|
| `gaming.user` | `"gamer"` | 専用ユーザ名 |
| `gaming.libraryDir` | `null` | ライブラリ配置先（マウント後に `0700` で作成） |
| `gaming.wivrnNvenc` | `false` | WiVRn を CUDA（NVENC）対応でビルド（既定の Vulkan Video で不足する場合のみ。CUDA は unfree のためソースビルド） |

## 初回導入

1. デスクトップ関連の変更を含むため `boot` で適用して再起動する。

   ```bash
   sudo nixos-rebuild boot --flake .#o25l
   ```

2. 専用ユーザのパスワードを設定する（リポジトリには置かない）。

   ```bash
   sudo passwd gamer
   ```

3. `gamer` が `/scratch/steam` へ到達できることを確認する（`/scratch` に他ユーザの実行権 `x` が必要）。

   ```bash
   ls -ld /scratch /scratch/steam
   systemctl status gaming-library.service
   ```

4. GDM で `gamer` にログインして Steam を起動し、「設定 → ストレージ」で `/scratch/steam` を既定ライブラリに設定する。

## VRChat

1. VRChat をインストールする。
2. プロパティ → 互換性で「Steam Play 互換ツールの使用を強制する」を有効にし、`proton-rtsp-…` を選択する（Proton Experimental では動画プレーヤが動作しない事例がある）。
3. VR で起動する場合は起動オプションに以下を設定する。

   ```text
   PRESSURE_VESSEL_FILESYSTEMS_RW=$XDG_RUNTIME_DIR/wivrn/comp_ipc %command%
   ```

### 既知の事象

- **Easy Anti-Cheat エラー**: Proton prefix（`<ライブラリ>/steamapps/compatdata/438100`）を退避し、Steam に再生成させる。
- **Unity Build & Test**: ローカルの VRChat クライアントを起動するためユーザ分離と両立しない。アップロード後に `gamer` 側で確認する。

## WiVRn（Pico 4）

1. ヘッドセットにサーバと同じ版の WiVRn クライアントを導入する（サーバ版は `wivrn-server --version` で確認）。
2. `gamer` でログインするとユーザサービス `wivrn.service` が起動する。

   ```bash
   systemctl --user status wivrn.service
   ```

3. ヘッドセットのクライアントから avahi で公開された `o25l` へ接続する。
4. WayVR はクライアントのアプリ一覧から起動し、space drag / rotate の割り当ては WayVR Dashboard → Settings → Controls で調整する。
5. 画質・遅延が不足する場合はホスト側で `gaming.wivrnNvenc = true;` を設定する。

注意: ポート 9757 は全インタフェースで開放される。信頼できない LAN ではホスト側で `services.wivrn.openFirewall = false;` を設定する。

## 環境の初期化

Steam クライアントの状態を作り直す場合は、`gamer` をログアウトした状態でホームを再作成する（ホームは system activation 時のみ作成されるため手動で作り直す）。

```bash
sudo rm -rf /home/gamer
sudo install -d -m 0700 -o gamer -g users /home/gamer
```

ライブラリ（`/scratch/steam`）は残るためゲームの再ダウンロードは不要である。ゲーム単位で Proton prefix（セーブデータ含む）を作り直す場合は `<ライブラリ>/steamapps/compatdata/<appid>` を削除する。

## Proton-RTSP の更新

1. [GitHub Releases](https://github.com/SpookySkeletons/proton-rtsp/releases) で公開後 7 日以上経過した安定版を確認する。
2. 対象 asset の SHA256 を取得し SRI 形式へ変換する。

   ```bash
   gh api repos/SpookySkeletons/proton-rtsp/releases/tags/proton-rtsp-<version> \
     --jq '.assets[] | select(.name | endswith(".tar.gz")) | .digest'
   nix hash convert --hash-algo sha256 --to sri <16 進表記>
   ```

3. `pkgs/proton-rtsp.nix` の `version` と `hash` を更新し、`nix flake check` を通す。
4. 適用後、Steam の VRChat 互換性設定で新しい版を選び直す（版ごとに表示名が変わる）。
