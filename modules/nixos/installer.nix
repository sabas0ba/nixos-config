# 導入用起動媒体（x86_64 の ISO、Raspberry Pi 5 の SD カードイメージ）の共通設定。
#
# 導入先の機器でこの媒体を起動すると、sshd が公開鍵認証のみで待ち受ける。
# 以降の作業（ディスクの初期化、NixOS の導入、鍵の登録）はすべて
# メイン PC から `nix run .#provision` で行う（docs/remote-setup.md）。
#
# installation-device.nix が既定で有効にする root のパスワードなしコンソールログインは
# 機器の前にいる場合の作業経路として残し、ネットワーク越しのログインは公開鍵に限る。
{
  lib,
  pkgs,
  ...
}:
{
  # installation-device.nix は sshd の自動起動を無効化（優先度 50）しているため、より強い優先度で有効にする。
  systemd.services.sshd.wantedBy = lib.mkOverride 40 [ "multi-user.target" ];

  services.openssh.settings = {
    PermitRootLogin = lib.mkForce "prohibit-password";
    PasswordAuthentication = false;
    KbdInteractiveAuthentication = false;
  };

  users.users.root.openssh.authorizedKeys.keys = import ../common/ssh-keys.nix;

  # 導入先で <host>.local として見つけられるよう mDNS で名前を公開する。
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

  # 導入先は btrfs（modules/disko/luks-btrfs.nix）であり ZFS は使用しないため、起動媒体から外す。
  boot.supportedFilesystems.zfs = lib.mkForce false;

  # 起動媒体は永続的な状態を持たないが、未設定時の警告を避けるため現行版を明示する。
  system.stateVersion = lib.mkDefault "26.05";

  # Secure Boot 鍵の登録（pkgs/provision）に使用する。
  environment.systemPackages = lib.optional pkgs.stdenv.hostPlatform.isx86_64 pkgs.sbctl;

  # x86_64 では画面に加えてシリアルポートにも起動ログを出す。画面のない機器や VM での
  # 調査に使う。最後に指定した tty0 が主コンソールになる。
  boot.kernelParams = lib.mkIf pkgs.stdenv.hostPlatform.isx86_64 [
    "console=ttyS0,115200"
    "console=tty0"
  ];
}
