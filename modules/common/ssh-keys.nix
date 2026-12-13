# 各ホストで生成したリモート接続用の公開鍵（.pub）。
# 秘密鍵は各ホストの ~/.ssh/ に留め、リポジトリには置かない。
# 参照先: modules/nixos/ssh.nix（管理用ユーザ）、modules/nixos/installer.nix（導入用起動媒体の root）、
# modules/nixos/remote-host.nix（initrd の root）。
[
  "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFcWs88LGdqtsFr1P5oKnoaKZsg0yLhgF7ovMrBu2rVa user@o25l-remote"
  "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHhdpOm4rDcKETKbbK5OeTDp+mjyfUZ7AVoZTr65Ng+f user@e14-remote"
]
