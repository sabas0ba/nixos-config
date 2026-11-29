{
  imports = [
    ./hardware-configuration.nix
    ../../modules/nixos/base.nix
    ../../modules/nixos/desktop/gnome.nix
    ../../modules/nixos/japanese.nix
    ../../modules/nixos/virtualisation.nix
  ];

  networking.hostName = "e14";

  system.stateVersion = "26.05";
}
