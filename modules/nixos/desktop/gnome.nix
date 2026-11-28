{ config, ... }: {
  services.xserver.videoDrivers = [ "nvidia" ];
  services.displayManager.gdm.enable = true;
  services.desktopManager.gnome.enable = true;
  hardware.graphics.enable = true;
  hardware.nvidia = {
    open = true;                 # RTX 2080 (Turing) は対応している
    modesetting.enable = true;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
  };
}
