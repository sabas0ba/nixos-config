# Web ブラウザ関連ソフトウェアスタック。
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.stacks.browser.enable = lib.mkEnableOption "Web browser software stack" // {
    default = true;
  };

  config = lib.mkIf config.stacks.browser.enable {
    home.packages = with pkgs; [
      google-chrome
    ];
  };
}
