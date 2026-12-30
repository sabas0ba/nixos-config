{ pkgs, ... }:
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/nixos/base.nix
    ../../modules/nixos/desktop/gnome.nix
    ../../modules/nixos/japanese.nix
    ../../modules/nixos/secureboot.nix
    ../../modules/nixos/ssh.nix
    ../../modules/nixos/tailscale.nix
    ../../modules/nixos/virtualisation.nix
  ];

  networking.hostName = "e14";

  # device パスは hardware-configuration.nix で定義されているため、TPM2 自動解除オプションのみマージする。
  boot.initrd.luks.devices."luks-d920204d-3f7c-4dda-82e8-b771ec6292e2".crypttabExtraOpts = [
    "tpm2-device=auto"
  ];

  services = {
    # ThinkPad E14 Gen 5 搭載の Goodix 27c6:550a 指紋センサ向け Lenovo 公式 TOD ドライバ。
    fprintd = {
      enable = true;
      tod = {
        enable = true;
        driver = pkgs.libfprint-2-tod1-goodix-550a;
      };
    };

    # カバー閉鎖で Sleep（AC 接続時も含む）、電源ボタンで Shutdown。
    # GNOME セッション中は電源ボタン一体型指紋センサの誤押下を防ぐため、
    # PowerKeyIgnoreInhibited は設定せず既定の確認ダイアログ（interactive）を維持する。
    logind.settings.Login = {
      HandleLidSwitch = "suspend";
      HandleLidSwitchExternalPower = "suspend";
      HandlePowerKey = "poweroff";
    };
  };

  system.stateVersion = "26.05";
}
