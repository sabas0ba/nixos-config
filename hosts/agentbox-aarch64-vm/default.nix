# agentbox-aarch64-rpi5 の導入手順を検証するための構成（tests/provision、docs/remote-setup.md「VM での検証」）。
# 実機には導入しない。
#
# agentbox-aarch64-rpi5 と同じモジュール（ディスク構成、FIRMWARE 起動パーティション、initrd の SSH
# による解除、管理用の SSH）を使い、Raspberry Pi 5 固有の部分（カーネル、ファームウェアによる起動、
# NIC ドライバ）だけを QEMU の aarch64 汎用 VM（virt マシン、UEFI）向けに置き換える。
# systemd-boot は FIRMWARE パーティション（/boot/firmware）に置く。
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/disko/luks-btrfs.nix
    ../../modules/nixos/base.nix
    ../../modules/nixos/firmware-boot-partition.nix
    ../../modules/nixos/remote-host.nix
    ../../modules/nixos/ssh.nix
  ];

  networking.hostName = "agentbox-aarch64-vm";

  boot = {
    loader.efi.efiSysMountPoint = "/boot/firmware";
    # VM のシリアルポート（PL011）にも起動ログを出す。最後に指定した tty0 が主コンソールになる。
    kernelParams = [
      "console=ttyAMA0,115200"
      "console=tty0"
    ];
  };

  remoteHost.initrdNetworkModules = [
    "virtio_pci"
    "virtio_net"
  ];

  system.stateVersion = "26.05";
}
