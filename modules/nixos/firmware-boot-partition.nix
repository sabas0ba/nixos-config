# 起動パーティションを、Raspberry Pi のファームウェアが読む FIRMWARE パーティション
# （/boot/firmware、vfat）とする設定。initrd の SSH ホスト鍵もこのパーティションに置く。
#
# modules/disko/luks-btrfs.nix と modules/nixos/remote-host.nix の選択肢を設定する。
# agentbox-aarch64-rpi5 で用いる。
{ lib, ... }:
{
  agentDisk.boot = {
    name = lib.mkDefault "FIRMWARE";
    # nixos-raspberrypi のブートローダが世代ごとのカーネルと initrd を置く場所。
    mountpoint = lib.mkDefault "/boot/firmware";
  };

  remoteHost.bootPartition = lib.mkDefault "/dev/disk/by-partlabel/disk-main-FIRMWARE";
}
