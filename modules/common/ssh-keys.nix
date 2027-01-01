# リモート接続用の公開鍵。秘密鍵は YubiKey PIV（Slot 9e / ECCP384）に格納し、リポジトリに入れない。
# 参照元: ssh.nix（管理用ユーザ）、installer.nix（起動媒体の root）、remote-host.nix（initrd の root）、
# gce.nix（root）。
# modules/common/ssh-policy.nix により ecdsa-sha2-nistp384 / ecdsa-sha2-nistp521 以外は拒否される。
# 生成・登録手順は docs/setup.md を参照。
[ ]
