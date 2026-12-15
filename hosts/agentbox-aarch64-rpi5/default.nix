# エージェント常駐用の Raspberry Pi 5（NVMe 起動）。`nix run .#provision` で導入する（docs/remote-setup.md）。
# TPM と Secure Boot がないため、LUKS は起動のたびに `nix run .#unlock` で解除する。
{
  lib,
  nixos-raspberrypi,
  ...
}:
{
  imports = [
    ./hardware-configuration.nix
    nixos-raspberrypi.nixosModules.raspberry-pi-5.base
    ../../modules/disko/luks-btrfs.nix
    ../../modules/nixos/base.nix
    ../../modules/nixos/remote-host.nix
    ../../modules/nixos/ssh.nix
  ];

  networking.hostName = "agentbox-aarch64-rpi5";

  boot.loader = {
    # ファームウェアがカーネルを直接読む方式に切り替える。
    systemd-boot.enable = lib.mkForce false;
    efi.canTouchEfiVariables = lib.mkForce false;
    raspberry-pi.bootloader = "kernel";
  };

  agentDisk.boot = {
    name = "FIRMWARE";
    # 世代ごとのカーネルと initrd の置き場所。
    mountpoint = "/boot/firmware";
  };

  remoteHost = {
    bootPartition = "/dev/disk/by-partlabel/disk-main-FIRMWARE";
    # 内蔵有線 NIC（RP1 の Cadence GEM）。
    initrdNetworkModules = [ "macb" ];
  };

  system.stateVersion = "26.05";
}
