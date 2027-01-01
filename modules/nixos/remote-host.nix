# 画面を接続せず LAN 越しに運用するホストの設定。
#
# - sshd を起動時から待ち受ける（ssh.nix の通常停止を上書き）。
# - initrd の SSH で LUKS のパスフレーズを受け付ける。TPM2 自動解除の失敗時もこの経路を使う。
#
# initrd の SSH ホスト鍵は、導入時に起動パーティション（ESP または FIRMWARE）へ生成し、起動時に読む。
# Nix store と initrd イメージには含めない。起動パーティションは暗号化しないため、
# 機器を物理的に入手した者は鍵を読める（docs/remote-setup.md）。
{
  config,
  lib,
  ...
}:
let
  sshPolicy = import ../common/ssh-policy.nix;
  cfg = config.remoteHost;
  hasAuthorizedKeys = config.users.users.user.openssh.authorizedKeys.keys != [ ];
  keyDir = "/run/initrd-ssh";
  keyFile = "${keyDir}/ssh_host_ecdsa_key";
in
{
  options.remoteHost = {
    bootPartition = lib.mkOption {
      type = lib.types.str;
      example = "/dev/disk/by-partlabel/disk-main-ESP";
      description = "initrd の SSH ホスト鍵を置く vfat パーティションのデバイスパス。";
    };

    initrdHostKeyPath = lib.mkOption {
      type = lib.types.str;
      default = "nixos-initrd-ssh/ssh_host_ecdsa_key";
      description = "bootPartition の中での initrd SSH ホスト鍵の相対パス。";
    };

    initrdSshPort = lib.mkOption {
      type = lib.types.port;
      default = 2222;
      description = ''
        initrd の SSH の待ち受けポート。通常起動後の sshd とホスト鍵が異なるため分ける。
      '';
    };

    initrdNetworkModules = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "initrd でネットワークを起動するために読み込む NIC ドライバ。";
    };
  };

  config = {
    # 初回起動から接続できるよう常時起動する。ssh.nix の mkForce（優先度 50）より優先する。
    systemd.services.sshd.wantedBy = lib.mkOverride 40 [ "multi-user.target" ];

    boot.initrd = {
      availableKernelModules = cfg.initrdNetworkModules;
      kernelModules = cfg.initrdNetworkModules;
      supportedFilesystems = [ "vfat" ];

      network = {
        enable = true;
        # 通常起動後は NetworkManager が設定するため、initrd のアドレスを消す。
        flushBeforeStage2 = true;
        udhcpc.enable = false;

        ssh = {
          # ssh-keys.nix が空の段階では initrd SSH の必須鍵 assertion を避けるため無効化する。
          enable = hasAuthorizedKeys;
          port = cfg.initrdSshPort;
          # 管理用ユーザと同じ公開鍵。
          authorizedKeys = config.users.users.user.openssh.authorizedKeys.keys;
          # ホスト鍵は Nix store を通さず、initrd-ssh-host-key で配置する。
          hostKeys = [ ];
          ignoreEmptyHostKeys = true;
          extraConfig = ''
            HostKey ${keyFile}
            PubkeyAcceptedAlgorithms ${lib.concatStringsSep "," sshPolicy.pubkeyAcceptedAlgorithms}
            HostKeyAlgorithms ${lib.concatStringsSep "," sshPolicy.hostKeyAlgorithms}
            KexAlgorithms ${lib.concatStringsSep "," sshPolicy.kexAlgorithms}
          '';
        };
      };

      systemd = {
        # TPM2 自動解除と initrd の SSH に必要。
        enable = true;

        network.networks."10-wired" = {
          matchConfig.Type = "ether";
          networkConfig.DHCP = "yes";
          # ルータの MAC アドレスによる固定割り当てを initrd でも効かせる。
          dhcpV4Config.ClientIdentifier = "mac";
        };

        # 起動パーティションを読み取り専用でマウントし、ホスト鍵を /run へ複写する。
        services.initrd-ssh-host-key = lib.mkIf hasAuthorizedKeys {
          description = "Copy the initrd SSH host key from the boot partition";
          wantedBy = [ "sshd.service" ];
          before = [ "sshd.service" ];
          unitConfig = {
            DefaultDependencies = false;
            RequiresMountsFor = [ "/run" ];
          };
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = ''
            set -eu
            mnt=${keyDir}/boot
            mkdir -p -m 0700 ${keyDir} "$mnt"
            udevadm wait --timeout=60 ${lib.escapeShellArg cfg.bootPartition}
            mount -t vfat -o ro,umask=0077 ${lib.escapeShellArg cfg.bootPartition} "$mnt"
            trap 'umount "$mnt"' EXIT
            install -m 0600 "$mnt"/${lib.escapeShellArg cfg.initrdHostKeyPath} ${keyFile}
          '';
        };
      };
    };
  };
}
