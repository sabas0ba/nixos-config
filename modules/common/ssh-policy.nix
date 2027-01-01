# SSH の暗号アルゴリズムポリシー（単一情報源）。
#
# NIST の暗号移行タイムライン（2026年12月改訂）に基づき、384 bit 未満の楕円曲線
# （Ed25519・NIST P-256）および RSA を拒否し、認証鍵・ホスト鍵は NIST P-384 / P-521
# のみを許可する。鍵交換は耐量子ハイブリッド（ML-KEM-768）を最優先とする。
# 参照元: modules/nixos/ssh.nix、installer.nix、remote-host.nix、gce.nix、home/user.nix、flake.nix。
{
  pubkeyAcceptedAlgorithms = [
    "ecdsa-sha2-nistp384"
    "ecdsa-sha2-nistp521"
  ];

  hostKeyAlgorithms = [
    "ecdsa-sha2-nistp384"
    "ecdsa-sha2-nistp521"
  ];

  kexAlgorithms = [
    "mlkem768x25519-sha256"
    "sntrup761x25519-sha512@openssh.com"
    "ecdh-sha2-nistp521"
    "ecdh-sha2-nistp384"
  ];

  hostKey = {
    type = "ecdsa";
    bits = 384;
    path = "/etc/ssh/ssh_host_ecdsa_key";
  };

  # 公開鍵文字列が許可アルゴリズム（ecdsa-sha2-nistp384 / ecdsa-sha2-nistp521）
  # のみであることを検証する。
  isAllowedPublicKey =
    key:
    let
      allowedPrefixes = [
        "ecdsa-sha2-nistp384 "
        "ecdsa-sha2-nistp521 "
      ];
    in
    builtins.any (
      prefix: builtins.substring 0 (builtins.stringLength prefix) key == prefix
    ) allowedPrefixes;
}
