# agentbox-aarch64-rpi5 の導入手順を検証する構成（tests/provision）。実機には導入しない。
# agentbox-aarch64-rpi5 と同じモジュールを使い、カーネル・起動方式・NIC ドライバだけを
# QEMU の virt マシン（UEFI）向けにする。systemd-boot は /boot/firmware に置く。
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

  # 検証用 VM の NVMe（tests/provision の serial=agentbox0）に限る。実機を誤って指定しても、
  # provision のディスク確認で止まる。
  agentDisk.device = "/dev/disk/by-id/nvme-QEMU_NVMe_Ctrl_agentbox0_1";

  boot = {
    loader.efi.efiSysMountPoint = "/boot/firmware";
    # シリアルポート（PL011）にも起動ログを出す。最後の tty0 が主コンソール。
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
