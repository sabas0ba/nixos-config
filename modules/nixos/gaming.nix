# Steam（Flatpak）・VRChat・WiVRn（スタンドアロン VR ヘッドセットへの無線ストリーミング）。
#
# 隔離方針: Steam は Flatpak（com.valvesoftware.Steam）へ一本化し、
#   Home Manager で権限 override を宣言的に固定する。
#   - 個人データの保護: Flatpak のマウント名前空間により主ユーザのホーム全体への
#     アクセスを遮断し（!home および XDG 各ディレクトリ無効化）、OS keyring
#     （org.freedesktop.secrets）も非公開とする。
#   - 環境汚染の防止: Steam 本体の自己更新・ランタイムは
#     ~/.var/app/com.valvesoftware.Steam に、ゲーム本体・Proton prefix・セーブデータは
#     ライブラリディレクトリに閉じる。
#   - 共有される領域: ネットワーク・/tmp・PipeWire・Wayland / XWayland・/nix/store（ro）。
#     カーネルは共有するため VM と同等の隔離ではない。
#
# 運用手順は docs/gaming.md を参照する。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.gaming;
  protonRtsp = pkgs.callPackage ../../pkgs/proton-rtsp.nix { };

  # Flatpak 版 Steam（com.valvesoftware.Steam）の権限 override。
  # 既定のホーム・XDG ディレクトリ許可を剥奪し、ライブラリ配置先・WiVRn 連携・
  # Nix store（Proton-RTSP および WiVRn OpenXR ランタイム参照用）のみを明示許可する。
  steamOverrideFilesystems = [
    "!home"
    "!xdg-desktop"
    "!xdg-documents"
    "!xdg-download"
    "!xdg-music"
    "!xdg-pictures"
    "!xdg-public-share"
    "!xdg-templates"
    "!xdg-videos"
    "xdg-run/wivrn"
    "xdg-config/openxr:ro"
    "xdg-config/openvr:ro"
    "/nix/store:ro"
  ]
  ++ lib.optional (cfg.libraryDir != null) "${cfg.libraryDir}:rw";

  steamOverrideText = ''
    [Context]
    filesystems=${lib.concatStringsSep ";" steamOverrideFilesystems};

    [Session Bus Policy]
    org.freedesktop.secrets=none
  '';
in
{
  options.gaming = {
    user = lib.mkOption {
      type = lib.types.str;
      default = "user";
      description = "Steam（Flatpak）・WiVRn を利用するユーザ名。";
    };

    libraryDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/scratch/steam";
      description = ''
        Steam ライブラリの配置先。
        null の場合は Flatpak 既定領域（~/.var/app/com.valvesoftware.Steam）のみを使う。
      '';
    };

    wivrnNvenc = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        WiVRn を CUDA（NVENC）対応でビルドする。既定のパッケージは Vulkan Video
        エンコーダを備えるため通常は不要。CUDA は unfree のためバイナリキャッシュが
        効かず、ソースビルドとなる。
      '';
    };
  };

  config = {
    services.flatpak.enable = true;

    # コントローラ・VR デバイス向け udev ルール（ネイティブ Steam を入れずに有効化する）。
    hardware.steam-hardware.enable = true;

    # ゲームの X11 クライアントを gamescope 内の XWayland に閉じ込める用途で使う。
    programs.gamescope.enable = true;

    services.wivrn = {
      enable = true;
      package = lib.mkIf cfg.wivrnNvenc (pkgs.wivrn.override { cudaSupport = true; });
      # TCP/UDP 9757。全インタフェースで開くため、信頼できる LAN でのみ使用する。
      openFirewall = lib.mkDefault true;
      autoStart = true;
    };

    # 上流モジュールは全ての一般ユーザのセッションで WiVRn を起動するため、
    # 対象ユーザのセッションに限定する。
    systemd.user.services.wivrn.unitConfig.ConditionUser = lib.mkForce cfg.user;

    # ライブラリの配置先が nofail の暗号化ディスク上にある場合、tmpfiles では
    # マウント前のルート FS 側へディレクトリを作り得る。RequiresMountsFor で
    # マウント完了を待ち、マウントに失敗した場合は作成しない。
    systemd.services.gaming-library = lib.mkIf (cfg.libraryDir != null) {
      description = "Create Steam library directory for ${cfg.user}";
      wantedBy = [ "multi-user.target" ];
      unitConfig.RequiresMountsFor = cfg.libraryDir;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.coreutils}/bin/install -d -m 0700 -o ${cfg.user} -g users ${cfg.libraryDir}";
      };
    };

    # Flatpak 版 Steam の権限 override・Proton-RTSP・WayVR を対象ユーザへ配置する。
    home-manager.users.${cfg.user} = {
      home = {
        # WayVR（旧 WlxOverlay-S）: VR 内のデスクトップ表示と playspace mover
        # （space drag・space rotate）。WiVRn クライアントのアプリ一覧から起動する。
        packages = [ pkgs.wayvr ];

        # VRChat 動画プレーヤ向け Proton-RTSP を Flatpak 版 Steam の互換ツールへ配置する。
        # 実体は /nix/store への symlink となるため、override で /nix/store:ro を許可している。
        file.".var/app/com.valvesoftware.Steam/data/Steam/compatibilitytools.d/proton-rtsp-${protonRtsp.version}".source =
          protonRtsp.steamcompattool;
      };

      xdg.dataFile."flatpak/overrides/com.valvesoftware.Steam".text = steamOverrideText;
    };
  };
}
