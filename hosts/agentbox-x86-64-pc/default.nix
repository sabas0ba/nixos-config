# エージェント常駐用の小型 PC（x86_64、例: Intel N100 機）。
# 画面・キーボードを接続せず、メイン PC から `nix run .#provision` で導入する（docs/remote-setup.md）。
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
    # 小型 PC で一般的な有線 NIC（Realtek、Intel）と、VM での検証に用いる NIC のドライバ。
    initrdNetworkModules = [
      "r8169"
      "igc"
      "igb"
      "e1000e"
      "virtio_net"
    ];
  };

  # 導入時に systemd-cryptenroll で登録した TPM2 の鍵で自動解除する。
  # 失敗した場合は initrd の SSH（remoteHost.initrdSshPort）からパスフレーズを入力する。
  boot.initrd.luks.devices.crypted.crypttabExtraOpts = [ "tpm2-device=auto" ];

  system.stateVersion = "26.05";
}
