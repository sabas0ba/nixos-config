# エージェント常駐用の小型 PC（x86_64、例: N100 機）。`nix run .#provision` で導入する（docs/remote-setup.md）。
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/disko/luks-btrfs.nix
    ../../modules/nixos/base.nix
    ../../modules/nixos/remote-host.nix
    ../../modules/nixos/secureboot.nix
    ../../modules/nixos/ssh.nix
  ];

  networking.hostName = "agentbox-x86-64-pc";

  remoteHost = {
    bootPartition = "/dev/disk/by-partlabel/disk-main-ESP";
    # 一般的な有線 NIC（Realtek、Intel）と VM 検証用。
    initrdNetworkModules = [
      "r8169"
      "igc"
      "igb"
      "e1000e"
      "virtio_net"
    ];
  };

  # TPM2 で自動解除する。失敗時は initrd の SSH から入力する。
  boot.initrd.luks.devices.crypted.crypttabExtraOpts = [ "tpm2-device=auto" ];

  system.stateVersion = "26.05";
}
