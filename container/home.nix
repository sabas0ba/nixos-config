# コンテナ（home/user.nix の検証用 OCI イメージ）向けの home-manager 差分。
#
# NixOS モジュール経由では home.username・homeDirectory が users.users から与えられる
# ため、standalone で評価するここで明示する。GUI アプリのスタックはコンテナで
# 起動できず、vendor 配布物の取得も伴うため無効化し、CLI・agent 設定・git・ssh 等の
# ユーザ環境のみを残す。GNOME の設定は VM で確かめる。
{ lib, options, ... }:
{
  home = {
    username = "user";
    homeDirectory = "/home/user";
  };

  # GNOME の dconf 設定は D-Bus セッションの無いコンテナでは書き込めず、activation が
  # 失敗する。GNOME は VM（docs/vm.md）で確かめる。
  dconf.enable = false;

  # 一覧を手で持つと、スタック追加時に無効化し忘れて GUI アプリが入るため、
  # 宣言済みの options.stacks から全スタックを取って無効化する。
  stacks = lib.mapAttrs (_: _: { enable = lib.mkForce false; }) options.stacks;
}
