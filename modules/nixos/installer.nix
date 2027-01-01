# 導入用起動媒体（x86_64 の ISO、Raspberry Pi 5 の SD カードイメージ）の共通設定。
# sshd は公開鍵認証のみ。導入はメイン PC から `nix run .#provision` で行う（docs/remote-setup.md）。
# root のパスワードなしログイン（installation-device.nix の既定）はコンソールでのみ使える。
{
  lib,
  pkgs,
  ...
}:
let
  sshPolicy = import ../common/ssh-policy.nix;
  sshKeys = import ../common/ssh-keys.nix;
in
{
  assertions = [
    {
      assertion = builtins.all sshPolicy.isAllowedPublicKey sshKeys;
      message = "modules/common/ssh-keys.nix に許可外の公開鍵が含まれている（ecdsa-sha2-nistp384 / ecdsa-sha2-nistp521 のみ許可）。";
    }
  ];

  # installation-device.nix の自動起動無効化（優先度 50）より優先する。
  systemd.services.sshd.wantedBy = lib.mkOverride 40 [ "multi-user.target" ];

  services.openssh = {
    hostKeys = [ sshPolicy.hostKey ];
    settings = {
      PermitRootLogin = lib.mkForce "prohibit-password";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PubkeyAcceptedAlgorithms = lib.concatStringsSep "," sshPolicy.pubkeyAcceptedAlgorithms;
      HostKeyAlgorithms = lib.concatStringsSep "," sshPolicy.hostKeyAlgorithms;
      KexAlgorithms = lib.concatStringsSep "," sshPolicy.kexAlgorithms;
    };
  };

  users.users.root.openssh.authorizedKeys.keys = sshKeys;

  # mDNS で nixos-installer.local として公開する。
  networking.hostName = "nixos-installer";
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
    publish = {
      enable = true;
      addresses = true;
    };
  };

  # 導入先は btrfs のため ZFS を外す。
  boot.supportedFilesystems.zfs = lib.mkForce false;

  # 未設定時の警告を避ける。
  system.stateVersion = lib.mkDefault "26.05";

  # Secure Boot 鍵の登録（pkgs/provision）に使う。
  environment.systemPackages = lib.optional pkgs.stdenv.hostPlatform.isx86_64 pkgs.sbctl;

  # 画面のない機器や VM の調査用にシリアルポートにも出す。最後の tty0 が主コンソール。
  boot.kernelParams = lib.mkIf pkgs.stdenv.hostPlatform.isx86_64 [
    "console=ttyS0,115200"
    "console=tty0"
  ];
}
