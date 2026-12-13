# 画面・キーボードを接続せずに LAN 越しで運用するホスト向けの設定。
#
# - 起動時から sshd を待ち受ける（ssh.nix の「通常停止」を上書きする）。
# - initrd でネットワークと SSH を起動し、LUKS のパスフレーズを LAN 越しに入力できるようにする。
#   TPM2 で自動解除するホストでは、自動解除に失敗した場合の入力経路となる。
#
# initrd の SSH ホスト鍵は Nix store にも initrd イメージにも含めない。導入時
# （pkgs/provision）に暗号化されていない起動パーティション（ESP または Raspberry Pi の
# FIRMWARE パーティション）へ生成し、initrd の起動時にそこから読み出す。起動パーティションは
# 暗号化されないため、機器を物理的に入手できる者はこの鍵を読める。initrd の SSH 接続先が
# 正規の機器であることは、この前提の範囲でのみ保証される（docs/remote-setup.md）。
{
  config,
  lib,
  ...
}:
let
  cfg = config.remoteHost;
  keyDir = "/run/initrd-ssh";
  keyFile = "${keyDir}/ssh_host_ed25519_key";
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
      default = "nixos-initrd-ssh/ssh_host_ed25519_key";
      description = "bootPartition の中での initrd SSH ホスト鍵の相対パス。";
    };

    initrdSshPort = lib.mkOption {
      type = lib.types.port;
      default = 2222;
      description = ''
        initrd の SSH の待ち受けポート。通常起動後の sshd（22）とホスト鍵が異なるため、
        接続元の known_hosts で別のエントリとして扱えるようポートを分ける。
      '';
    };

    initrdNetworkModules = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "initrd でネットワークを起動するために読み込む NIC ドライバ。";
    };
  };

  config = {
    # 導入後の初回起動から LAN 越しに接続できるよう、起動時に待ち受ける。
    # ssh.nix は mkForce（優先度 50）で無効化しているため、それより強い優先度で上書きする。
    systemd.services.sshd.wantedBy = lib.mkOverride 40 [ "multi-user.target" ];

    boot.initrd = {
      availableKernelModules = cfg.initrdNetworkModules;
      kernelModules = cfg.initrdNetworkModules;
      supportedFilesystems = [ "vfat" ];

      network = {
        enable = true;
        # 通常起動後は NetworkManager が NIC を設定するため、initrd で得たアドレスを残さない。
        flushBeforeStage2 = true;
        udhcpc.enable = false;

        ssh = {
          enable = true;
          port = cfg.initrdSshPort;
          # 管理用ユーザと同じ公開鍵で initrd の root に接続する。
          authorizedKeys = config.users.users.user.openssh.authorizedKeys.keys;
          # ホスト鍵は Nix store を経由させず、下記の initrd-ssh-host-key で配置する。
          hostKeys = [ ];
          ignoreEmptyHostKeys = true;
          extraConfig = ''
            HostKey ${keyFile}
          '';
        };
      };

      systemd = {
        # TPM2 による自動解除と initrd の SSH は systemd ベースの initrd を前提とする。
        enable = true;

        network.networks."10-wired" = {
          matchConfig.Type = "ether";
          networkConfig.DHCP = "yes";
          # ルータの MAC アドレスによる固定割り当てが initrd でも効くよう、
          # DHCP のクライアント識別子に MAC アドレスを使う。
          dhcpV4Config.ClientIdentifier = "mac";
        };

        # 起動パーティションを読み取り専用でマウントし、ホスト鍵を tmpfs（/run）へ複写する。
        services.initrd-ssh-host-key = {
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
