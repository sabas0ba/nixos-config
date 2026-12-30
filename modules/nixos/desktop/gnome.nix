{
  config,
  lib,
  pkgs,
  ...
}:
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

  systemd = lib.mkIf config.services.gnome.gnome-remote-desktop.enable {
    # Remote Login（ログイン画面からの RDP）の自動起動を無効化する。
    services.gnome-remote-desktop.wantedBy = lib.mkForce [ ];

    # Desktop Sharing は dconf に有効状態が残るため、ログイン毎に無効へ戻して切り忘れを防ぐ。
    user.services.gnome-remote-desktop-reset = {
      description = "Disable GNOME Remote Desktop sharing on session start";
      after = [ "dbus.service" ];
      before = [ "gnome-remote-desktop.service" ];
      wantedBy = [ "graphical-session.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${pkgs.gnome-remote-desktop}/bin/grdctl rdp disable";
      };
    };
  };
}
