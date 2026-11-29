# オンデマンド SSH サーバ（公開鍵認証専用・通常停止）。
#
# ホスト間通信の入口を SSH 1 本に集約する。不要時は sshd を自動起動せず、
# 接続を受ける側でのみ `sudo systemctl start sshd` を実行して一時開放する
# （`sudo systemctl stop sshd` または再起動で再び閉じる）。
#
# Tailscale 移行時は `services.openssh.openFirewall = false;` とし、
# `networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 22 ];` のみ許可する。
{ lib, ... }:
{
  services = {
    openssh = {
      enable = true;
      openFirewall = lib.mkDefault true;
      startWhenNeeded = false;
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
        X11Forwarding = false;
        AllowAgentForwarding = false;
      };
    };

    # ローカル LAN 内で <host>.local（mDNS）による名前解決を行う。
    # Tailscale（MagicDNS）移行時はホスト側または別モジュールで無効化できる。
    avahi = {
      enable = lib.mkDefault true;
      nssmdns4 = lib.mkDefault true;
      openFirewall = lib.mkDefault true;
      publish = {
        enable = lib.mkDefault true;
        addresses = lib.mkDefault true;
      };
    };
  };

  # 起動時の自動待ち受けを無効化し、明示的な `systemctl start sshd` 時のみ稼働させる。
  systemd.services.sshd.wantedBy = lib.mkForce [ ];

  # 各ホストで生成したリモート接続用の公開鍵（.pub）を登録する。
  # 秘密鍵は各ホストの ~/.ssh/ に留め、リポジトリには置かない。
  users.users.user.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFcWs88LGdqtsFr1P5oKnoaKZsg0yLhgF7ovMrBu2rVa user@o25l-remote"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHhdpOm4rDcKETKbbK5OeTDp+mjyfUZ7AVoZTr65Ng+f user@e14-remote"
  ];
}
