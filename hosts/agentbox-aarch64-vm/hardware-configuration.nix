# 導入前の仮の内容。導入時に provision が nixos-generate-config --no-filesystems の結果で置き換える。
{ lib, ... }:
{
  nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";
}
