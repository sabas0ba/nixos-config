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

  # github.com 向けのクライアント設定。GitHub は P-384 以上のホスト鍵を提供しないため、
  # 提供されるアルゴリズムの中から選ぶ。自ホスト向けの上記の値には影響しない。
  github = {
    # github.com のホスト鍵は Ed25519・P-256・RSA-3072 の 3 種。NIST は 384 bit 未満の
    # 楕円曲線を非推奨とし、RSA（2048 bit 以上）は 2028 年末まで acceptable とするため RSA を選ぶ。
    # https://csrc.nist.gov/projects/crypto-transitions/timelines
    hostKeyAlgorithms = [ "rsa-sha2-512" ];

    # 公式の公開値（SHA256:uNiVztksCsDhcc0u9e8BujQXVUpKZIDTMczCvj3tD2s）。
    # https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/githubs-ssh-key-fingerprints
    hostKey = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQCj7ndNxQowgcQnjshcLrqPEiiphnt+VTTvDP6mHBL9j1aNUkY4Ue1gvwnGLVlOhGeYrnZaMgRK6+PKCUXaDbC7qtbW8gIkhL7aGCsOr/C56SJMy/BCZfxd1nWzAOxSDPgVsmerOBYfNqltV9/hWCqBywINIR+5dIg6JTJ72pcEpEjcYgXkE2YEFXV1JHnsKgbLWNlhScqb2UmyRkQyytRLtL+38TGxkxCflmO+5Z8CSSNY7GidjMIZ7Q4zMjA2n1nGrlTDkzwDCsw+wqFPGQA179cnfGWOWRVruj16z6XyvxvjJwbz0wQZ75XK5tKSb7FNyeIEs4TT4jk+S4dhPeAUC5y+bDYirYgM4GC7uEnztnZyaVWQ7B381AK4Qdrwt51ZqExKbQpTUNn+EjqoTwvqNj4kqx5QUCI0ThS/YkOxJCXmPUWZbhjpCg56i+2aB6CmK2JGhn57K5mj0MNdBXA4/WnwH6XoPWJzK5Nyu2zB3nAZp+S5hpQs+p1vN1/wsjk=";

    # 耐量子ハイブリッドのみとし、楕円曲線・DH 単独の鍵交換へフォールバックしない。
    # https://github.blog/changelog/2026-09-22-security-improvements-for-ssh/
    # https://github.blog/engineering/platform-security/post-quantum-security-for-ssh-access-on-github/
    kexAlgorithms = [
      "mlkem768x25519-sha256"
      "sntrup761x25519-sha512"
      "sntrup761x25519-sha512@openssh.com"
    ];

    # 256 bit 鍵の AEAD のみ。
    ciphers = [
      "aes256-gcm@openssh.com"
      "chacha20-poly1305@openssh.com"
    ];

    # ssh-ed25519 は GitHub に登録済みの既存鍵のために残す。P-384 鍵へ移行した後に削除する。
    pubkeyAcceptedAlgorithms = [
      "ecdsa-sha2-nistp384"
      "ecdsa-sha2-nistp521"
      "ssh-ed25519"
    ];
  };
}
