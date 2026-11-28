{ pkgs, lib, ... }:
let
  telemetry = import ../common/telemetry.nix;
  tomlFormat = pkgs.formats.toml { };
in
{
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  boot.loader = {
    systemd-boot.enable = true;
    systemd-boot.configurationLimit = 10;
    efi.canTouchEfiVariables = true;
  };
  networking.networkmanager.enable = true;
  time.timeZone = lib.mkDefault "Asia/Tokyo";

  i18n = {
    defaultLocale = lib.mkDefault "en_US.UTF-8";
    extraLocaleSettings = {
      LC_ADDRESS = lib.mkDefault "ja_JP.UTF-8";
      LC_IDENTIFICATION = lib.mkDefault "ja_JP.UTF-8";
      LC_MEASUREMENT = lib.mkDefault "ja_JP.UTF-8";
      LC_MONETARY = lib.mkDefault "ja_JP.UTF-8";
      LC_NAME = lib.mkDefault "ja_JP.UTF-8";
      LC_NUMERIC = lib.mkDefault "ja_JP.UTF-8";
      LC_PAPER = lib.mkDefault "ja_JP.UTF-8";
      LC_TELEPHONE = lib.mkDefault "ja_JP.UTF-8";
      LC_TIME = lib.mkDefault "ja_JP.UTF-8";
    };
  };

  users.users.user = {
    isNormalUser = true;
    description = "user";
    extraGroups = [
      "wheel"
      "networkmanager"
      "dialout"
    ];
  };
  zramSwap.enable = true;
  nixpkgs.config.allowUnfree = true;
  environment = {
    systemPackages = with pkgs; [ git ];

    # Codex CLI の system 層設定。telemetry を環境変数で制御できず、
    # user 層 (~/.codex/config.toml) は Codex 自身が書き込むため system 層へ置く。
    etc."codex/config.toml".source = tomlFormat.generate "codex-config.toml" {
      analytics.enabled = false;
      feedback.enabled = false;
      otel.metrics_exporter = "none";
      shell_environment_policy.set = telemetry;
    };
  };
}
