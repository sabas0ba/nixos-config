# 起動パーティションを FIRMWARE（/boot/firmware、vfat）にする。initrd の SSH ホスト鍵もここに置く。
# agentbox-aarch64-rpi5 と agentbox-aarch64-vm が使う。
{ lib, ... }:
{
  agentDisk.boot = {
    name = lib.mkDefault "FIRMWARE";
    # 世代ごとのカーネルと initrd の置き場所。
    mountpoint = lib.mkDefault "/boot/firmware";
  };

  remoteHost.bootPartition = lib.mkDefault "/dev/disk/by-partlabel/disk-main-FIRMWARE";
}
