# GCE の VM 向け設定と取り込み用イメージ（docs/gce.md）。base.nix・ssh.nix と組み合わせる。
#
# - system.build.gceImage: disk.raw を収めた tar.gz。GPT、ESP（systemd-boot）と ext4 のルート、UEFI 起動。
# - GCE のメタデータによる SSH 鍵配布、OS Login、ゲストエージェントは使わない。
# - SSH は ssh-keys.nix の公開鍵のみで、sshd は常時起動。user はパスワードなし（sudo 不可）で、
#   管理は root で接続して行う。
{
  config,
  lib,
  pkgs,
  modulesPath,
  ...
}:
{
  imports = [
    "${modulesPath}/profiles/headless.nix"
    "${modulesPath}/profiles/qemu-guest.nix"
  ];

  fileSystems = {
    "/" = {
      device = "/dev/disk/by-label/nixos";
      fsType = "ext4";
      autoResize = true;
    };
    "/boot" = {
      device = "/dev/disk/by-label/ESP";
      fsType = "vfat";
      options = [ "umask=0077" ];
    };
  };
  boot = {
    growPartition = true;
    # GCE のシリアルコンソールはシリアルポート 1。
    kernelParams = [ "console=ttyS0" ];
    # 永続ディスクはマシンタイプにより virtio-scsi か NVMe（virtio-scsi は qemu-guest.nix が含める）。
    initrd.availableKernelModules = [ "nvme" ];
    # イメージ作成時は UEFI 変数を書けないため、既定の起動パス（EFI/BOOT/BOOTX64.EFI）で起動する。
    loader.efi.canTouchEfiVariables = lib.mkForce false;
  };

  networking = {
    # メタデータサーバが時刻同期の提供元を兼ねる。
    extraHosts = ''
      169.254.169.254 metadata.google.internal
    '';
    timeServers = [ "metadata.google.internal" ];
  };

  services = {
    openssh = {
      settings.PermitRootLogin = lib.mkForce "prohibit-password";
      # ホスト鍵は ed25519 の 1 つだけ。シリアル出力で照合する。
      hostKeys = [
        {
          type = "ed25519";
          path = "/etc/ssh/ssh_host_ed25519_key";
        }
      ];
    };
    # GCE の VPC は mDNS を中継しない。
    avahi.enable = false;
    # スマートカードを接続しない。
    pcscd.enable = false;
  };

  # 入口が SSH だけのため、ssh.nix の無効化（mkForce）より優先して常時起動する。
  # TCP 22 は ssh.nix の sshd-firewall が開ける。
  systemd.services.sshd.wantedBy = lib.mkOverride 40 [ "multi-user.target" ];

  # 起動のたびに、ホスト公開鍵を `ssh-host-key: <ホスト名> <種類> <公開鍵>` の形でシリアルコンソールへ出す。
  # get-serial-port-output で読み、初回接続の照合に使う。他の出力と混ざらないよう前に改行を入れる。
  systemd.services.ssh-host-key-console = {
    description = "Print the SSH host public key to the serial console";
    wantedBy = [ "multi-user.target" ];
    requires = [ "sshd-keygen.service" ];
    after = [ "sshd-keygen.service" ];
    serviceConfig = {
      Type = "oneshot";
      StandardOutput = "tty";
      TTYPath = "/dev/ttyS0";
    };
    script = lib.concatMapStrings (key: ''
      printf '\nssh-host-key: %s %s\n' ${lib.escapeShellArg config.networking.hostName} "$(cut -d' ' -f1,2 ${lib.escapeShellArg "${key.path}.pub"})"
    '') config.services.openssh.hostKeys;
  };

  users.users.root.openssh.authorizedKeys.keys = import ../common/ssh-keys.nix;

  system.build.gceImage = import "${modulesPath}/../lib/make-disk-image.nix" {
    inherit config lib pkgs;
    name = "gce-image-${config.networking.hostName}";
    baseName = config.networking.hostName;
    format = "raw";
    partitionTableType = "efi";
    # 構成は flake で管理するため、/etc/nixos と channel を含めない。
    copyChannel = false;
    # GCE の取り込み形式（disk.raw は 1 GiB の整数倍）。https://docs.cloud.google.com/compute/docs/import/import-existing-image
    postVM = ''
      cd "$out"
      mv "$diskImage" disk.raw
      gib=$((1024 * 1024 * 1024))
      size="$(${pkgs.coreutils}/bin/stat -c %s disk.raw)"
      ${pkgs.coreutils}/bin/truncate -s $(( (size + gib - 1) / gib * gib )) disk.raw
      ${pkgs.gptfdisk}/bin/sgdisk -e disk.raw
      ${pkgs.gnutar}/bin/tar --format=oldgnu -Sc disk.raw | ${pkgs.gzip}/bin/gzip -6 >${lib.escapeShellArg "${config.networking.hostName}.raw.tar.gz"}
      rm disk.raw
    '';
  };
}
