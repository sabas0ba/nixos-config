{ pkgs, ... }:
let
  libfprintMafp8800 = pkgs.callPackage ../../pkgs/libfprint-mafp8800.nix { };
in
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

  networking.hostName = "gmp2";

  boot = {
    # device パスは hardware-configuration.nix で定義されているため、TPM2 自動解除オプションのみマージする。
    initrd.luks.devices."luks-cd8bae92-0b72-46f6-b57a-dd99312d4388".crypttabExtraOpts = [
      "tpm2-device=auto"
    ];

    # 内蔵 7 インチ液晶（DSI-1）はネイティブ縦型パネルが横向きに実装されているため、
    # コンソール（LUKS パスフレーズ入力・TTY）と DRM パネル向き（GDM・GNOME Wayland）を横向きに補正する。
    kernelParams = [
      "fbcon=rotate:1"
      "video=DSI-1:panel_orientation=right_side_up"
    ];

    # MAFP8800 指紋センサの SPI 通信用カーネルモジュール。
    # 1 フレーム読込（20,480 バイト）が既定の spidev バッファ（4,096 バイト）を超え、
    # 分割転送になると CS が切れて画像後半が欠落するため 32,768 バイトへ拡張する。
    kernelModules = [ "spidev" ];
    extraModprobeConfig = ''
      options spidev bufsiz=32768
    '';
  };

  hardware = {
    # Intel N250 / Core i3-N300 内蔵 GPU の VA-API / Quick Sync 動画デコード支援。
    graphics.extraPackages = with pkgs; [
      intel-media-driver
      vpl-gpu-rt
    ];

    # 内蔵加速度センサ（mxc4005）による 2-in-1 画面回転とタブレットモード検知を有効化する。
    sensor.iio.enable = true;
  };

  environment.etc = {
    # データ用 microSD カード（o25l と同じラベル命名・TPM2 自動解除構成）。
    # 未挿入時でも起動を妨げないよう nofail を付与する。
    crypttab.text = ''
      archive LABEL=archive-luks none tpm2-device=auto,nofail
    '';

    # 内蔵タッチパッド（ALPS 36b6:c001）が INPUT_PROP_BUTTONPAD（面押し込み式クリックパッド）を
    # 誤報告するため、そのままでは独立した物理マウスボタン（左・中・右クリック）が正常に機能しない。
    # buttonpad 属性を除外し、物理ボタン付きタッチパッドとして libinput に認識させる。
    "libinput/local-overrides.quirks".text = ''
      [GPD MicroPC 2 Touchpad]
      MatchName=ALPS0001:00 36B6:C001 Touchpad
      MatchUdevType=touchpad
      MatchDMIModalias=dmi:*:svnGPD:pnG1688-08:*
      AttrInputProp=-INPUT_PROP_BUTTONPAD
    '';
  };

  fileSystems."/archive" = {
    device = "/dev/mapper/archive";
    fsType = "btrfs";
    options = [
      "compress=zstd"
      "noatime"
      "nofail"
    ];
  };

  # 出荷時 BIOS（v2.15 等）では s2idle スリープ復帰時にタッチパネル（Ilitek ILTP7807）の
  # I2C-HID 再初期化が行われず無応答になることがあるため、復帰時にドライバを再バインドする。
  systemd.services.gmp2-touchscreen-resume = {
    description = "Rebind GPD MicroPC 2 touchscreen after sleep";
    after = [
      "suspend.target"
      "hibernate.target"
      "hybrid-sleep.target"
      "suspend-then-hibernate.target"
    ];
    wantedBy = [
      "suspend.target"
      "hibernate.target"
      "hybrid-sleep.target"
      "suspend-then-hibernate.target"
    ];
    serviceConfig.Type = "oneshot";
    script = ''
      dev="i2c-ILTP7807:00"
      drv="/sys/bus/i2c/drivers/i2c_hid_acpi"
      if [ -e "$drv/$dev" ]; then
        printf '%s' "$dev" > "$drv/unbind"
        sleep 1
        printf '%s' "$dev" > "$drv/bind"
      elif [ -e "/sys/bus/i2c/devices/$dev" ] && [ -w "$drv/bind" ]; then
        printf '%s' "$dev" > "$drv/bind"
      fi
    '';
  };

  services = {
    # 電源ボタン一体型の指紋センサ（Microarray MAFP8800、SPI 接続: acpi:MAFP8800）。
    # 標準 libfprint 未対応のため upstream MR !580 適用版 libfprint で fprintd を構成する。
    fprintd = {
      enable = true;
      package = pkgs.fprintd.override { libfprint = libfprintMafp8800; };
    };

    # libfprint-mafp8800 が生成する 70-libfprint-2.rules（acpi:MAFP8800: の spidev バインド）を適用する。
    udev.packages = [ libfprintMafp8800 ];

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
