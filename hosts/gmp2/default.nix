{ pkgs, ... }:
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/nixos/base.nix
    ../../modules/nixos/desktop/gnome.nix
    ../../modules/nixos/japanese.nix
    ../../modules/nixos/secureboot.nix
    ../../modules/nixos/ssh.nix
    ../../modules/nixos/virtualisation.nix
  ];

  networking.hostName = "gmp2";

  # 内蔵 7 インチ液晶はネイティブ縦型パネルが横向きに実装されているため、
  # コンソール（LUKS パスフレーズ入力・TTY）を右 90 度回転して横向き表示に合わせる。
  # 実機導入後に LUKS を使う場合は e14 と同様に boot.initrd.luks.devices."luks-<uuid>".crypttabExtraOpts
  # へ [ "tpm2-device=auto" ] を追加する。
  boot.kernelParams = [ "fbcon=rotate:1" ];

  hardware = {
    # Intel N250 / Core i3-N300 内蔵 GPU の VA-API / Quick Sync 動画デコード支援。
    graphics.extraPackages = with pkgs; [
      intel-media-driver
      vpl-gpu-rt
    ];

    # 内蔵加速度センサ（mxc4005）による 2-in-1 画面回転とタブレットモード検知を有効化する。
    sensor.iio.enable = true;
  };

  services = {
    # 電源ボタン一体型の指紋センサ（Microarray 系）。標準 libfprint ドライバで待ち受ける。
    fprintd.enable = true;

    # NVMe SSD の週次 TRIM と SMART 健全性・温度監視。
    fstrim.enable = true;
    smartd.enable = true;

    # Intel Alder Lake-N / Twin Lake 向けの熱・電力スロットリング制御。
    thermald.enable = true;

    # カバー閉鎖で Sleep（AC 接続時も含む）、電源ボタンで Shutdown。
    # GNOME セッション中は電源ボタン一体型指紋センサの誤押下を防ぐため、
    # PowerKeyIgnoreInhibited は設定せず既定の確認ダイアログ（interactive）を維持する。
    logind.settings.Login = {
      HandleLidSwitch = "suspend";
      HandleLidSwitchExternalPower = "suspend";
      HandlePowerKey = "poweroff";
    };
  };

  # 自動回転機能自体は残しつつ、既定では回転ロックを有効にして普段の意図しない回転を防ぐ。
  # 回転させたいときは GNOME 右上のクイック設定から「自動回転」を切り替える。
  home-manager.users.user.dconf.settings."org/gnome/settings-daemon/peripherals/touchscreen" = {
    orientation-lock = true;
  };

  system.stateVersion = "26.05";
}
