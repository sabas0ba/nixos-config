# Steam・VRChat・WiVRn（スタンドアロン VR ヘッドセットへの無線ストリーミング）。
#
# 隔離方針: ゲームは専用ユーザ（既定 gamer）の GNOME セッションでのみ実行する。
#   - 個人データの保護: 主ユーザのホームは homeMode 700（NixOS 既定）のため読めない。
#     gamer は wheel・networkmanager・docker 等の特権グループに属さない。
#   - 環境汚染の防止: Steam 本体の自己更新・ランタイムは gamer のホームに、Proton prefix・
#     セーブデータはライブラリディレクトリに閉じる。gamer には home-manager を当てず、
#     ホームは破棄・再作成できる使い捨ての領域として扱う。
#   - 入力デバイス・PipeWire・クリップボード・XWayland はセッション単位で分離される。
#     ネットワーク・/tmp・system D-Bus・/nix/store は共有される（読み取りが主）。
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
in
{
  options.gaming = {
    user = lib.mkOption {
      type = lib.types.str;
      default = "gamer";
      description = "Steam・VR を実行する専用ユーザ名。";
    };

    libraryDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/scratch/steam";
      description = ''
        専用ユーザのみが読み書きできる Steam ライブラリの配置先。
        null の場合はホーム配下の既定ライブラリのみを使う。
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
    users.users.${cfg.user} = {
      isNormalUser = true;
      description = "Steam / VR（個人データから分離）";
      # 特権グループには属させない。パスワードはリポジトリに置かず、
      # 導入後に `sudo passwd <user>` で設定する（docs/gaming.md）。
      extraGroups = [ ];
      # WayVR（旧 WlxOverlay-S）: VR 内のデスクトップ表示と playspace mover
      # （space drag・space rotate）。WiVRn クライアントのアプリ一覧から起動する。
      packages = [ pkgs.wayvr ];
    };

    programs = {
      steam = {
        enable = true;
        # VRChat の動画プレーヤ向け。ゲームごとに Steam の互換性設定で選択する。
        extraCompatPackages = [ protonRtsp ];
      };
      # ゲームの X11 クライアントを gamescope 内の XWayland に閉じ込める用途で使う。
      gamescope.enable = true;
    };

    services.wivrn = {
      enable = true;
      package = lib.mkIf cfg.wivrnNvenc (pkgs.wivrn.override { cudaSupport = true; });
      # TCP/UDP 9757。全インタフェースで開くため、信頼できる LAN でのみ使用する。
      openFirewall = lib.mkDefault true;
      autoStart = true;
      # Steam（pressure-vessel）に WiVRn の OpenXR ランタイムを自動検出させる。
      steam.importOXRRuntimes = true;
    };

    # 上流モジュールは全ての一般ユーザのセッションで WiVRn を起動するため、
    # 専用ユーザのセッションに限定する（主ユーザ側でポートを待ち受けない）。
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
  };
}
