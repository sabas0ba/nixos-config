# 導入前の仮の内容。`nix run .#provision -- agentbox-x86-64-pc <address>` が導入先で
# nixos-generate-config --no-filesystems を実行し、このファイルを生成結果で置き換える。
# ファイルシステムは modules/disko/luks-btrfs.nix で定義する。
{ lib, ... }:
{
  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
}
