{
  config,
  lib,
  pkgs,
  ...
}:
let
  # オンデマンド RDP デスクトップ共有の開閉ヘルパー。
  #
  # NixOS では nixpkgs #361163（GNOME Control Center #3281）により GNOME 設定の
  # 「リモートデスクトップ」UI が表示されないため、CLI から完結させる。
  # 機密情報をディスク・keyring に残さないよう、TLS 証明書と秘密鍵は
  # $XDG_RUNTIME_DIR（tmpfs）へ一時生成し、接続パスワードは毎回ワンタイム生成して
  # off 時およびセッション開始時リセットで両方消去する。
  rdpShare = pkgs.writeShellApplication {
    name = "rdp-share";
    runtimeInputs = with pkgs; [
      coreutils
      dconf
      gnome-remote-desktop
      openssl
      systemd
    ];
    text = ''
      usage() {
        cat <<'USAGE'
      使い方:
        rdp-share on [--view-only]   一時 TLS 証明書とワンタイムパスワードを生成し RDP を有効化
        rdp-share off                RDP を無効化し認証情報と一時証明書・秘密鍵を消去
        rdp-share status             現在の状態を表示（パスワードは表示しない）
      USAGE
      }

      runtime_dir="''${XDG_RUNTIME_DIR:?XDG_RUNTIME_DIR が未設定です}/gnome-remote-desktop"
      cert_path="$runtime_dir/rdp-tls.crt"
      key_path="$runtime_dir/rdp-tls.key"

      cmd="''${1:-}"
      case "$cmd" in
      on)
        view_only=0
        if [ "''${2:-}" = "--view-only" ]; then
          view_only=1
        elif [ "$#" -gt 1 ]; then
          usage >&2
          exit 2
        fi

        umask 077
        rm -rf "$runtime_dir"
        mkdir -p "$runtime_dir"
        chmod 700 "$runtime_dir"

        host_cn="$(uname -n)"
        openssl req -newkey rsa:2048 -nodes -x509 -days 1 \
          -keyout "$key_path" \
          -out "$cert_path" \
          -subj "/CN=''${host_cn}-rdp" >/dev/null 2>&1
        chmod 600 "$key_path"

        password="$(openssl rand -base64 18 | tr '+/' '-_' | tr -d '=')"

        grdctl rdp set-port 3389
        grdctl rdp disable-port-negotiation
        grdctl rdp set-tls-cert "$cert_path"
        grdctl rdp set-tls-key "$key_path"
        grdctl rdp set-credentials "$USER" "$password"
        if [ "$view_only" -eq 1 ]; then
          grdctl rdp enable-view-only
        else
          grdctl rdp disable-view-only
        fi
        grdctl rdp enable

        printf 'RDP デスクトップ共有を有効化しました（ポート 3389 / SSH トンネル経由専用）。\n'
        printf '  ユーザ名:         %s\n' "$USER"
        printf '  ワンタイム PW:    %s\n' "$password"
        if ! systemctl is-active --quiet sshd.service 2>/dev/null; then
          printf '  注意: sshd が停止中です。接続前に sudo systemctl start sshd を実行してください。\n'
        fi
        printf '  終了時:           rdp-share off\n'
        ;;
      off)
        grdctl rdp disable >/dev/null 2>&1 || true
        grdctl rdp clear-credentials >/dev/null 2>&1 || true
        dconf reset /org/gnome/desktop/remote-desktop/rdp/tls-cert >/dev/null 2>&1 || true
        dconf reset /org/gnome/desktop/remote-desktop/rdp/tls-key >/dev/null 2>&1 || true
        rm -rf "$runtime_dir"
        systemctl --user stop gnome-remote-desktop.service >/dev/null 2>&1 || true
        ;;
      status)
        grdctl status
        ;;
      -h | --help | "")
        usage
        ;;
      *)
        usage >&2
        exit 2
        ;;
      esac
    '';
  };
in
{
  security.rtkit.enable = true;

  services = {
    displayManager.gdm.enable = true;
    desktopManager.gnome.enable = true;

    # オンデマンド RDP（デスクトップ共有）。ファイアウォールは開放せず SSH トンネル経由のみとする。
    gnome.gnome-remote-desktop.enable = lib.mkDefault true;

    xserver.xkb = {
      layout = "us";
      variant = "";
    };

    printing.enable = true;

    pulseaudio.enable = false;
    pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
    };
  };

  fonts = {
    packages = with pkgs; [
      nerd-fonts.symbols-only
    ];

    # 既存の等幅フォントを維持しつつ、不足する Nerd Font グリフ（Neovim 等）を単一幅の
    # Symbols Nerd Font Mono で補完する。
    fontconfig.defaultFonts.monospace = lib.mkDefault [
      "DejaVu Sans Mono"
      "Symbols Nerd Font Mono"
    ];
  };

  environment.systemPackages = lib.mkIf config.services.gnome.gnome-remote-desktop.enable [
    rdpShare
  ];

  systemd = lib.mkIf config.services.gnome.gnome-remote-desktop.enable {
    # Remote Login（ログイン画面からの RDP）の自動起動を無効化する。
    services.gnome-remote-desktop.wantedBy = lib.mkForce [ ];

    # Desktop Sharing は dconf に有効状態が残るため、ログイン毎に無効化と機密消去を行う。
    user.services.gnome-remote-desktop-reset = {
      description = "Disable GNOME Remote Desktop sharing and clear ephemeral credentials on session start";
      after = [ "dbus.service" ];
      before = [ "gnome-remote-desktop.service" ];
      wantedBy = [ "graphical-session.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${rdpShare}/bin/rdp-share off";
      };
    };
  };
}
