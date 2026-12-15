# ディスクを起動パーティション（vfat）と LUKS（btrfs サブボリューム）に分ける disko の定義。
# pkgs/provision が nixos-anywhere 経由で使う。
# パーティションラベルは disk-main-<名前>（例: /dev/disk/by-partlabel/disk-main-luks）。
{
  config,
  lib,
  ...
}:
let
  cfg = config.agentDisk;
  btrfsOptions = [
    "compress=zstd"
    "noatime"
  ];
in
{
  options.agentDisk = {
    device = lib.mkOption {
      type = lib.types.str;
      default = "/dev/nvme0n1";
      description = "導入先ディスク。導入時に全消去する。";
    };

    boot = {
      name = lib.mkOption {
        type = lib.types.str;
        default = "ESP";
        description = "起動パーティションの名前（パーティションラベルは disk-main-<name>）。";
      };
      mountpoint = lib.mkOption {
        type = lib.types.str;
        default = "/boot";
        description = "起動パーティションのマウント先。";
      };
      size = lib.mkOption {
        type = lib.types.str;
        default = "1G";
        description = "起動パーティションの容量。";
      };
    };

    luksPartLabel = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "/dev/disk/by-partlabel/disk-main-luks";
      description = "LUKS パーティションのデバイスパス（導入手順の鍵登録で参照する）。";
    };
  };

  config.disko.devices.disk.main = {
    type = "disk";
    inherit (cfg) device;
    content = {
      type = "gpt";
      partitions = {
        ${cfg.boot.name} = {
          priority = 1;
          inherit (cfg.boot) size;
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            inherit (cfg.boot) mountpoint;
            mountOptions = [ "umask=0077" ];
          };
        };
        luks = {
          size = "100%";
          content = {
            type = "luks";
            name = "crypted";
            # 初期化時のみ使う。pkgs/provision が --disk-encryption-keys で一時的に置く。
            passwordFile = "/tmp/secret.key";
            settings.allowDiscards = true;
            content = {
              type = "btrfs";
              extraArgs = [ "-f" ];
              subvolumes = {
                "/root" = {
                  mountpoint = "/";
                  mountOptions = btrfsOptions;
                };
                "/home" = {
                  mountpoint = "/home";
                  mountOptions = btrfsOptions;
                };
                "/nix" = {
                  mountpoint = "/nix";
                  mountOptions = btrfsOptions;
                };
              };
            };
          };
        };
      };
    };
  };
}
