# リモート接続用の公開鍵。秘密鍵は各ホストの ~/.ssh/ に置き、リポジトリに入れない。
# 参照元: ssh.nix（管理用ユーザ）、installer.nix（起動媒体の root）、remote-host.nix（initrd の root）、
# gce.nix（root）。
[
  "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFcWs88LGdqtsFr1P5oKnoaKZsg0yLhgF7ovMrBu2rVa user@o25l-remote"
  "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHhdpOm4rDcKETKbbK5OeTDp+mjyfUZ7AVoZTr65Ng+f user@e14-remote"
  "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICDn8PIWyKdSM3CIfdQP4T/0ON9ovYkCdW11m7B/lJDE user@gmp2-remote"
]
