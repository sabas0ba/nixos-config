# コミュニケーション関連ソフトウェアスタック。
#
# nixpkgs の pkgs.discord（1.0.159）は既定で disableUpdates = true になっており、
# 起動時に SKIP_HOST_UPDATE を自動設定するため NixOS の強制更新ブロックを回避できる。
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.stacks.communication.enable =
    lib.mkEnableOption "Communication software stack (Discord)"
    // {
      default = true;
    };

  config = lib.mkIf config.stacks.communication.enable {
    home.packages = with pkgs; [
      discord
    ];
  };
}
