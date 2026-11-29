{
  imports = [
    ./hardware-configuration.nix
    ../../modules/nixos/base.nix
    ../../modules/nixos/desktop/gnome.nix
    ../../modules/nixos/japanese.nix
    ../../modules/nixos/secureboot.nix
    ../../modules/nixos/virtualisation.nix
  ];

  networking.hostName = "e14";

  # device パスは hardware-configuration.nix で定義されているため、TPM2 自動解除オプションのみマージする。
  boot.initrd.luks.devices."luks-d920204d-3f7c-4dda-82e8-b771ec6292e2".crypttabExtraOpts = [
    "tpm2-device=auto"
  ];

  system.stateVersion = "26.05";
}
