# Google Compute Engine（GCE）の VM として動かす設定と、GCE に取り込むディスクイメージ。
#
# - `system.build.gceImage` が、GCE の取り込み形式（`disk.raw` を収めた tar.gz）のイメージを
#   出力する。ディスクは GPT で、ESP（systemd-boot）と ext4 のルートを持ち、UEFI で起動する。
#   ルートは初回起動時にディスク全体へ拡張する。
# - GCE のメタデータによる SSH 鍵の配布、OS Login、ゲストエージェントは使わない。SSH は
#   modules/common/ssh-keys.nix の公開鍵による認証だけとし、sshd を常時起動する。
# - 管理用ユーザ `user` にはパスワードを設定しない（sudo は使えない）。構成の更新などの管理は
#   上記の公開鍵による root の SSH 接続で行う（docs/remote-setup.md）。
#
# modules/nixos/base.nix、modules/nixos/ssh.nix と組み合わせて用いる。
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
    # GCE はシリアルポート 1 の出力をシリアルコンソールとして提供する。
    kernelParams = [ "console=ttyS0" ];
    # 永続ディスクはマシンタイプにより virtio-scsi または NVMe で接続される
    # （virtio-scsi は qemu-guest.nix が含める）。
    initrd.availableKernelModules = [ "nvme" ];
    # イメージの作成時は UEFI 変数を書き込めないため、ESP の既定の起動パス
    # （EFI/BOOT/BOOTX64.EFI）から起動する。
    loader.efi.canTouchEfiVariables = lib.mkForce false;
  };

  networking = {
    # メタデータサーバ（169.254.169.254）が時刻同期の提供元を兼ねる。
    extraHosts = ''
      169.254.169.254 metadata.google.internal
    '';
    timeServers = [ "metadata.google.internal" ];
  };

  services = {
    openssh = {
      settings.PermitRootLogin = lib.mkForce "prohibit-password";
      # ホスト鍵は初回起動時に生成する ed25519 の 1 つだけとし、下記のシリアル出力で照合する。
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

  # 接続の入口が SSH だけのため、modules/nixos/ssh.nix の起動時無効化（mkForce）より優先して
  # 常時起動する。ファイアウォールの TCP 22 は ssh.nix の sshd-firewall が sshd と連動して開ける。
  systemd.services.sshd.wantedBy = lib.mkOverride 40 [ "multi-user.target" ];

  # 初回接続時にホスト鍵を照合できるよう、起動のたびにホスト公開鍵を known_hosts の行の形
  # （`<ホスト名> <種類> <公開鍵>`）で、`ssh-host-key: ` に続けてシリアルコンソールへ出力する。
  # 出力は GCE の API（`gcloud compute instances get-serial-port-output`）で読める。他の出力と
  # 同じ行に混ざらないよう、前に改行を入れる。
  systemd.services.ssh-host-key-console = {
    description = "Print the SSH host public key to the serial console";
    wantedBy = [ "multi-user.target" ];
    wants = [ "sshd-keygen.service" ];
    after = [ "sshd-keygen.service" ];
    serviceConfig = {
      Type = "oneshot";
      StandardOutput = "tty";
      TTYPath = "/dev/ttyS0";
    };
    script = lib.concatMapStrings (key: ''
      printf '\nssh-host-key: %s %s\n' ${config.networking.hostName} "$(cut -d' ' -f1,2 ${key.path}.pub)"
    '') config.services.openssh.hostKeys;
  };

  users.users.root.openssh.authorizedKeys.keys = import ../common/ssh-keys.nix;

  system.build.gceImage = import "${modulesPath}/../lib/make-disk-image.nix" {
    inherit config lib pkgs;
    name = "gce-image-${config.networking.hostName}";
    baseName = config.networking.hostName;
    format = "raw";
    partitionTableType = "efi";
    # 構成は flake で管理するため、/etc/nixos と nix channel をイメージに含めない。
    copyChannel = false;
    # GCE の取り込み形式。https://cloud.google.com/compute/docs/import/import-existing-image
    postVM = ''
      cd "$out"
      mv "$diskImage" disk.raw
      ${pkgs.gnutar}/bin/tar --format=oldgnu -Sc disk.raw | ${pkgs.gzip}/bin/gzip -6 >${config.networking.hostName}.raw.tar.gz
      rm disk.raw
    '';
  };
}
