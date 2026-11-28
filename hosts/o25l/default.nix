{
  imports = [
    ./hardware-configuration.nix
    ../../modules/nixos/base.nix
    ../../modules/nixos/desktop/gnome.nix
    ../../modules/nixos/japanese.nix
    ../../modules/nixos/nvidia.nix
  ];
  networking.hostName = "o25l";
  boot.initrd.luks.devices."luks-2c7a89f5-6795-4c56-a533-180b56fb6e15".device =
    "/dev/disk/by-uuid/2c7a89f5-6795-4c56-a533-180b56fb6e15";
  system.stateVersion = "26.05";
}
