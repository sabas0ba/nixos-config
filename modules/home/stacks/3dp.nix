# 3D プリンタ関連ソフトウェアスタック。
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.stacks.printing3d.enable =
    lib.mkEnableOption "3D printing software stack (Bambu Studio)"
    // {
      default = true;
    };

  config = lib.mkIf config.stacks.printing3d.enable {
    home.packages = [
      (pkgs.callPackage ../../../pkgs/bambu-studio.nix { })
    ];
  };
}
