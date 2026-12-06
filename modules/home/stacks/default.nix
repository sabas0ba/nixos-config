# 用途別に分割したユーザ向けソフトウェアスタックの入口。
#
# 全カテゴリが既定で有効（default = true）だが、特定ホストや流用先で不要なカテゴリを
# 無効化したい場合は、ホスト側で 1 行上書きできる（例:
# `home-manager.users.user.stacks.printing3d.enable = false;`）。
{
  imports = [
    ./3dp.nix
    ./browser.nix
    ./communication.nix
    ./dev.nix
    ./remote.nix
    ./vrcdev.nix
  ];
}
