{
  imports = [
    ./hardware-configuration.nix
    ../../modules/nixos/avahi.nix
    ../../modules/nixos/base.nix
    ../../modules/nixos/desktop/gnome.nix
    ../../modules/nixos/gaming.nix
    ../../modules/nixos/japanese.nix
    ../../modules/nixos/nvidia.nix
    ../../modules/nixos/secureboot.nix
    ../../modules/nixos/ssh.nix
    ../../modules/nixos/tailscale.nix
    ../../modules/nixos/virtualisation.nix
  ];
  networking.hostName = "o25l";
  boot.initrd.luks.devices."luks-2c7a89f5-6795-4c56-a533-180b56fb6e15" = {
    device = "/dev/disk/by-uuid/2c7a89f5-6795-4c56-a533-180b56fb6e15";
    crypttabExtraOpts = [ "tpm2-device=auto" ];
  };

  # データ用ディスク。起動ごとに nvme デバイス番号が入れ替わり得るため、
  # crypttab は LUKS ラベルで指定する。TPM2 未登録時はパスフレーズ入力へ
  # フォールバックする。
  environment.etc.crypttab.text = ''
    scratch LABEL=scratch-luks none tpm2-device=auto,nofail
    archive LABEL=archive-luks none tpm2-device=auto,nofail
  '';

  fileSystems = {
    "/scratch" = {
      device = "/dev/mapper/scratch";
      fsType = "btrfs";
      options = [
        "compress=zstd"
        "noatime"
        "nofail"
      ];
    };
    "/archive" = {
      device = "/dev/mapper/archive";
      fsType = "btrfs";
      options = [
        "compress=zstd"
        "noatime"
        "nofail"
      ];
    };
  };

  gaming.libraryDir = "/scratch/steam";

  system.stateVersion = "26.05";
}
