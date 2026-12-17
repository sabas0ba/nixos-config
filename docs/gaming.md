# ゲーム環境（Steam・VRChat・WiVRn）

`modules/nixos/gaming.nix` による Steam（Flatpak）・VRChat・WiVRn の構成仕様と運用手順をまとめる（現在は `o25l` のみ有効）。

## 隔離方針

Steam は Flatpak 版（`com.valvesoftware.Steam`）へ一本化し、主ユーザのセッションからユーザ切り替えなしで利用する。Home Manager で権限 override（`~/.local/share/flatpak/overrides/com.valvesoftware.Steam`）を宣言的に固定し、個人データの保護と環境汚染の防止を図る。

| 対象 | 扱い |
|---|---|
| 主ユーザのホーム・XDG 各ディレクトリ | `!home` および `!xdg-*` によりマウント名前空間から遮断 |
| Discord 連携ソケット | `!xdg-run/app/com.discordapp.Discord` により遮断 |
| OS keyring（Secret Service） | `org.freedesktop.secrets=none` により D-Bus 経由のアクセスを遮断 |
| リムーバブルメディア（UDisks2） | `org.freedesktop.UDisks2=none` により System Bus 経由のアクセスを遮断 |
| `ssh-agent`・`pcscd`・`cups`・`gpg-agent` | `sockets=!ssh-auth;!pcsc;!cups;!gpg-agent;` により明示的に遮断 |
| デバイス（`/dev/video*`・`/dev/hidraw*` 等） | `devices=!all;dri;input;` により GPU と evdev 入力のみ許可（Web カメラ・YubiKey FIDO2 等の `hidraw` デバイスを遮断） |
| Steam 本体・ランタイム | `~/.var/app/com.valvesoftware.Steam` に閉じる |
| ゲームライブラリ | `gaming.libraryDir`（`o25l` は `/scratch/steam`）のみ `rw` で許可 |
| WiVRn 連携 | `xdg-run/wivrn`・`xdg-config/openxr:ro`・`xdg-config/openvr:ro` を許可 |
| `/nix/store` | `ro` で許可（Proton-RTSP および WiVRn OpenXR ランタイムの参照用） |
| WiVRn サーバ | `gaming.user` セッションでのみ起動（`ConditionUser`） |
| ネットワーク・`/tmp`・PipeWire・Wayland / XWayland | ホスト（主ユーザセッション）と共有 |

カーネル・ネットワーク・XWayland は共有するため VM と同等の隔離ではない。Steam クライアント本体が XWayland 依存のため `sockets=!x11` は適用していないが、普段使うアプリはネイティブ Wayland とし、必要に応じてゲームを `gamescope` 内で起動する。`devices=!all;dri;input;` により `hidraw` を使うコントローラ機能（DualSense / Switch Pro のジャイロ等）は制限されるため、必要な場合は override を見直す。より強い隔離が必要な場合は GPU パススルー VM や物理分離を検討する。Steam 内のブラウザでは個人・業務アカウントにログインしない運用とし、Steam Guard（2FA）を有効化する。

## 構成要素・オプション

| 要素 | 内容 |
|---|---|
| `services.flatpak` | Flatpak 実行基盤（`gaming-flatpak-apps.service` が Flathub から `--user` で未導入アプリを自動導入） |
| `hardware.steam-hardware` | コントローラ・VR デバイス向け udev ルール |
| Flatpak override | `~/.local/share/flatpak/overrides/com.valvesoftware.Steam` を Home Manager で宣言的配置 |
| `pkgs/proton-rtsp.nix` | VRChat 動画プレーヤ（AVPro）向け Media Foundation 修正版 Proton（`compatibilitytools.d` へ symlink 配置） |
| `programs.gamescope` | 入れ子コンポジタ実行用 |
| `services.wivrn` | スタンドアロン VR ヘッドセット向け OpenXR 無線ストリーミング（TCP/UDP 9757 開放） |
| `gaming.libraryDir` | Steam ライブラリの配置先（`o25l` は `/scratch/steam`） |
| WayVR | 旧 WlxOverlay-S。VR 内デスクトップ表示と space drag / rotate |

| オプション | 既定値 | 説明 |
|---|---|---|
| `gaming.user` | `"user"` | Steam（Flatpak）・WiVRn を利用するユーザ名 |
| `gaming.flatpakApps` | `[ "com.valvesoftware.Steam" ]` | Flathub から `--user` で自動導入する Flatpak アプリ ID 一覧（未導入分のみ導入、自動更新は行わない） |
| `gaming.libraryDir` | `null` | ライブラリ配置先（マウント後に `0700` で作成） |
| `gaming.wivrnNvenc` | `false` | WiVRn を CUDA（NVENC）対応でビルド（既定の Vulkan Video で不足する場合のみ。CUDA は unfree のためソースビルド） |

## 初回導入

1. デスクトップ・Flatpak 関連の変更を含むため `boot` で適用して再起動する。

   ```bash
   sudo nixos-rebuild boot --flake .#o25l
   ```

2. 再起動後、`gaming-flatpak-apps.service` により Flathub リモートの登録と `gaming.flatpakApps`（既定: `com.valvesoftware.Steam`）の導入が非同期で実行される。進行状況と導入結果を確認する（オフライン起動等で失敗した場合は再実行する）。

   ```bash
   systemctl status gaming-flatpak-apps.service
   journalctl -u gaming-flatpak-apps.service -f
   flatpak list --user
   ```

   失敗時に再実行する場合:

   ```bash
   sudo systemctl start gaming-flatpak-apps.service
   ```

3. 権限 override（既定マニフェストとの差分含む）とライブラリディレクトリを確認する。

   ```bash
   flatpak info --show-permissions com.valvesoftware.Steam
   flatpak override --user --show com.valvesoftware.Steam
   ls -ld /scratch /scratch/steam
   systemctl status gaming-library.service
   ```

4. Steam を起動し、「設定 → ストレージ」で `/scratch/steam` を既定ライブラリに設定する。

## 旧専用ユーザ（`gamer`）構成からの移行

以前の `gamer` ユーザ分離構成から移行する場合は、再起動後に `/scratch/steam` の所有権を主ユーザへ変更し、不要になった `/home/gamer` を削除する。

```bash
sudo chown -R user:users /scratch/steam
sudo rm -rf /home/gamer
```

## VRChat

1. VRChat をインストールする。
2. プロパティ → 互換性で「Steam Play 互換ツールの使用を強制する」を有効にし、`proton-rtsp-…` を選択する（Proton Experimental では動画プレーヤが動作しない事例がある）。
3. VR で起動する場合は起動オプションに以下を設定する。

   ```text
   PRESSURE_VESSEL_IMPORT_OPENXR_1_RUNTIMES=1 PRESSURE_VESSEL_FILESYSTEMS_RW=$XDG_RUNTIME_DIR/wivrn %command%
   ```

### 既知の事象

- **Easy Anti-Cheat エラー**: Proton prefix（`<ライブラリ>/steamapps/compatdata/438100`）を退避し、Steam に再生成させる。

## WiVRn（Pico 4）

1. ヘッドセットにサーバと同じ版の WiVRn クライアントを導入する（サーバ版は `wivrn-server --version` で確認）。
2. ログインするとユーザサービス `wivrn.service` が起動する。

   ```bash
   systemctl --user status wivrn.service
   ```

3. ヘッドセットのクライアントから avahi で公開された `o25l` へ接続する。
4. WayVR はクライアントのアプリ一覧から起動し、space drag / rotate の割り当ては WayVR Dashboard → Settings → Controls で調整する。
5. 画質・遅延が不足する場合はホスト側で `gaming.wivrnNvenc = true;` を設定する。

注意: ポート 9757 は全インタフェースで開放される。信頼できない LAN ではホスト側で `services.wivrn.openFirewall = false;` を設定する。

## 環境の初期化

Steam クライアントの状態を作り直す場合は、Steam を終了した状態で Flatpak のデータ領域を削除する。

```bash
rm -rf ~/.var/app/com.valvesoftware.Steam
```

削除後は `nixos-rebuild switch`（または Home Manager の再適用）を実行し、`compatibilitytools.d` 内の `proton-rtsp` シンボリックリンクを再配置する。ライブラリ（`/scratch/steam`）は残るためゲームの再ダウンロードは不要である。ゲーム単位で Proton prefix（セーブデータ含む）を作り直す場合は `<ライブラリ>/steamapps/compatdata/<appid>` を削除する。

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
