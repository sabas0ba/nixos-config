{
  config,
  pkgs,
  lib,
  ...
}:
let
  telemetry = import ../common/telemetry.nix;
  tomlFormat = pkgs.formats.toml { };
in
{
  # 全ホスト・全ユーザ・GUI セッションへの telemetry 無効化（環境変数と管理ポリシー）。
  imports = [ ./telemetry.nix ];

  nix = {
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      auto-optimise-store = true;
      # nix-direnv のキャッシュが週次 GC で消えて再評価・再ビルドにならないよう保持する。
      keep-outputs = true;
      keep-derivations = true;
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };
  };

  services = {
    # btrfs ファイルシステムが存在するホストでのみ既定有効化する（ext4 ホストや VM での assertion 失敗を防ぐ）。
    btrfs.autoScrub = {
      enable = lib.mkDefault (lib.any (fs: fs.fsType == "btrfs") (lib.attrValues config.fileSystems));
      interval = lib.mkDefault "monthly";
    };

    # YubiKey（PIV・OpenPGP・age-plugin-yubikey 等）向けのスマートカードデーモン。
    pcscd.enable = lib.mkDefault true;
  };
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

  # VS Code 拡張（Claude Code、Antigravity、Python、Rust 等）が配置する
  # 汎用 Linux 向け動的リンクバイナリを実行できるようにする。
  programs.nix-ld.enable = true;

  environment = {
    systemPackages = with pkgs; [ git ];

    # 各リポジトリの devShell は独自の nixpkgs の pcsclite を使うため、ホストの pcscd と
    # 版が異なると "Communication protocol mismatch" で接続できない。クライアント側の
    # libpcsclite が通信処理を、pcscd と同じ nixpkgs の libpcsclite_real へ委譲するよう指定する。
    variables.LIBPCSCLITE_DELEGATE = lib.mkIf config.services.pcscd.enable "${lib.getLib pkgs.pcsclite}/lib/libpcsclite_real.so.1";

    # Codex CLI の system 層設定。user 層 (~/.codex/config.toml) は Codex 自身が
    # 書き込むため、telemetry 無効化は system 層に配置する。
    etc."codex/config.toml".source = tomlFormat.generate "codex-config.toml" {
      analytics.enabled = false;
      feedback.enabled = false;
      otel.metrics_exporter = "none";
      shell_environment_policy.set = telemetry;

      # 認証情報を平文 (~/.codex/auth.json) ではなく OS keyring へ保存する。
      # "auto" は失敗時に平文へ退避するため "keyring" を明示する（D-Bus session bus 必須）。
      cli_auth_credentials_store = "keyring";
    };
  };
}
