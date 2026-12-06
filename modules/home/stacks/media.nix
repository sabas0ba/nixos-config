# メディア再生関連ソフトウェアスタック。
#
# 開発環境とは直接関係しない娯楽用途のため、他のスタックと異なり既定では無効（default = false）とする。
# 導入するホストでは `home-manager.users.user.stacks.media.enable = true;` で明示的に有効化する。
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.stacks.media.enable = lib.mkEnableOption "Media software stack (Spotify)";

  config = lib.mkIf config.stacks.media.enable {
    home.packages = with pkgs; [
      # Spotify 公式デスクトップクライアント（unfree・Snap 配布物の展開パッケージ）。
      spotify
    ];
  };
}
