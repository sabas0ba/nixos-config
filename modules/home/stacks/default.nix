# 用途別に分割したユーザ向けソフトウェアスタックの入口。
#
# 基本カテゴリは既定で有効（default = true）、開発と直接関係しない娯楽系（media）は
# 既定で無効（default = false）とする。ホスト側で 1 行上書きして切り替えられる（例:
# `home-manager.users.user.stacks.printing3d.enable = false;`、
# `home-manager.users.user.stacks.media.enable = true;`）。
{
  imports = [
    ./3dp.nix
    ./browser.nix
    ./communication.nix
    ./dev.nix
    ./media.nix
    ./remote.nix
    ./vrcdev.nix
  ];
}
