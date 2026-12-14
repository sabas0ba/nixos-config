# エージェント常駐用の Raspberry Pi 5（NVMe 起動）。
# 画面・キーボードを接続せず、メイン PC から `nix run .#provision` で導入する（docs/remote-setup.md）。
#
# TPM と UEFI Secure Boot を持たないため、LUKS は起動のたびに initrd の SSH から
# パスフレーズを入力して解除する（`nix run .#unlock`）。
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
    # base.nix の UEFI 向け設定を、Raspberry Pi のファームウェアが直接カーネルを読む方式に置き換える。
    systemd-boot.enable = lib.mkForce false;
    efi.canTouchEfiVariables = lib.mkForce false;
    raspberry-pi.bootloader = "kernel";
  };

  agentDisk.boot = {
    name = "FIRMWARE";
    # nixos-raspberrypi のブートローダが世代ごとのカーネルと initrd を置く場所。
    mountpoint = "/boot/firmware";
  };

  remoteHost = {
    bootPartition = "/dev/disk/by-partlabel/disk-main-FIRMWARE";
    # Raspberry Pi 5 の内蔵有線 NIC（RP1 経由の Cadence GEM）のドライバ。
    initrdNetworkModules = [ "macb" ];
  };

  system.stateVersion = "26.05";
}
