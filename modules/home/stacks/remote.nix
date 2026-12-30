# リモート接続・ファイル転送・RDP クライアント関連ソフトウェアスタック。
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.stacks.remote.enable =
    lib.mkEnableOption "Remote access, file transfer, and RDP client stack"
    // {
      default = true;
    };

  config = lib.mkIf config.stacks.remote.enable {
    home.packages = with pkgs; [
      openssh
      gnome-connections
      remmina
      rsync
      sshfs
    ];
  };
}
