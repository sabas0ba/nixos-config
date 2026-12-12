# VRChat 向けコンテンツ（アバター・ワールド・VPM パッケージ）開発スタック。
#
# Steam 実行環境（modules/nixos/gaming.nix の Flatpak サンドボックス）とは分離し、主ユーザに導入する。
# Unity Editor 本体は Unity Hub が ~/Unity/Hub 配下へ取得するため Nix 管理外となる。
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.stacks.vrcdev.enable =
    lib.mkEnableOption "VRChat content development stack (Unity Hub, ALCOM)"
    // {
      default = true;
    };

  config = lib.mkIf config.stacks.vrcdev.enable {
    home.packages = with pkgs; [
      # Unity Editor の取得・プロジェクト管理（unfree）。
      unityhub
      # VRChat Creator Companion の OSS 代替（vrc-get の GUI）。VPM パッケージの管理に使う。
      alcom
    ];
  };
}
