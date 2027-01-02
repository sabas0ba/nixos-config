# SSH クライアント設定・YubiKey PIV（OpenSC PKCS#11）連携・弱鍵生成ガード。
#
# modules/common/ssh-policy.nix に従い、認証鍵・ホスト鍵は ECDSA P-384 / P-521 のみ、
# 鍵交換は耐量子ハイブリッド（mlkem768x25519-sha256）を優先する。
# PATH 上の ssh-keygen をラップし、シェル種別を問わず非推奨アルゴリズムでの鍵生成を抑止する。
{
  pkgs,
  lib,
  ...
}:
let
  sshPolicy = import ../common/ssh-policy.nix;

  # Nix store 上の読み取り専用ファイルとして固定し、~/.ssh/known_hosts の内容に依存させない。
  githubKnownHosts = pkgs.writeText "github-known-hosts" ''
    github.com ${sshPolicy.github.hostKey}
  '';

  sshKeygenGuard = pkgs.writeShellApplication {
    name = "ssh-keygen";
    text = ''
      real_ssh_keygen="${pkgs.openssh}/bin/ssh-keygen"
      key_type=""
      key_bits=""
      next=""
      is_non_keygen=0

      for arg in "$@"; do
        if [ -n "$next" ]; then
          case "$next" in
            t) key_type="$arg" ;;
            b) key_bits="$arg" ;;
          esac
          next=""
          continue
        fi
        case "$arg" in
          -t) next="t" ;;
          -t*) key_type="''${arg#-t}" ;;
          -b) next="b" ;;
          -b*) key_bits="''${arg#-b}" ;;
          -[lFRHyieDBGTKcpQY]* | -h | --help) is_non_keygen=1 ;;
        esac
      done

      if [ "$is_non_keygen" -eq 1 ]; then
        exec "$real_ssh_keygen" "$@"
      fi

      if [ -z "$key_type" ]; then
        exec "$real_ssh_keygen" -t ecdsa -b 384 "$@"
      fi

      case "$key_type" in
        ecdsa)
          if [ -z "$key_bits" ]; then
            exec "$real_ssh_keygen" -b 384 "$@"
          fi
          case "$key_bits" in
            384 | 521)
              exec "$real_ssh_keygen" "$@"
              ;;
            *)
              printf 'ssh-keygen: ECDSA は 384 または 521 bit のみ許可されている（指定: %s）\n' "$key_bits" >&2
              exit 1
              ;;
          esac
          ;;
        *)
          printf 'ssh-keygen: %s は本環境のポリシーにより禁止されている（ECDSA P-384 / P-521、または YubiKey PIV を使用すること）\n' "$key_type" >&2
          exit 1
          ;;
      esac
    '';
  };
in
{
  # 全接続で Ed25519・P-256・RSA を拒否し、自ホストへの認証は YubiKey PIV（OpenSC PKCS#11）を使用する。
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    settings = {
      # GitHub は P-384 以上のホスト鍵を提供しないため、GitHub のホストに限り専用の設定を適用する。
      "github.com gist.github.com ssh.github.com" = {
        User = "git";
        PKCS11Provider = "${pkgs.opensc}/lib/opensc-pkcs11.so";
        HostKeyAlgorithms = lib.concatStringsSep "," sshPolicy.github.hostKeyAlgorithms;
        KexAlgorithms = lib.concatStringsSep "," sshPolicy.github.kexAlgorithms;
        Ciphers = lib.concatStringsSep "," sshPolicy.github.ciphers;
        PubkeyAcceptedAlgorithms = lib.concatStringsSep "," sshPolicy.github.pubkeyAcceptedAlgorithms;
        HostKeyAlias = "github.com";
        UserKnownHostsFile = "${githubKnownHosts}";
        GlobalKnownHostsFile = "/dev/null";
        StrictHostKeyChecking = "yes";
        UpdateHostKeys = "no";
      };
      "*" = {
        AddKeysToAgent = "no";
        ControlMaster = "no";
        HashKnownHosts = false;
        ServerAliveInterval = 60;
        ServerAliveCountMax = 3;
        PubkeyAcceptedAlgorithms = lib.concatStringsSep "," sshPolicy.pubkeyAcceptedAlgorithms;
        HostKeyAlgorithms = lib.concatStringsSep "," sshPolicy.hostKeyAlgorithms;
        KexAlgorithms = lib.concatStringsSep "," sshPolicy.kexAlgorithms;
      };
      "o25l" = {
        HostName = "o25l.local";
        User = "user";
        PKCS11Provider = "${pkgs.opensc}/lib/opensc-pkcs11.so";
      };
      "gmp2" = {
        HostName = "gmp2.local";
        User = "user";
        PKCS11Provider = "${pkgs.opensc}/lib/opensc-pkcs11.so";
      };
    };
  };

  home.packages = [
    pkgs.opensc
    # modules/home/stacks/remote.nix の openssh より優先して ssh-keygen のみラップする。
    (lib.hiPrio sshKeygenGuard)
  ];
}
