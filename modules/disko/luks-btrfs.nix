# 単一ディスクを「起動パーティション（vfat）+ LUKS（btrfs サブボリューム）」に分割する
# disko の定義。pkgs/provision から nixos-anywhere 経由でディスクの初期化に用いる。
#
# パーティションラベルは disko の命名規則により disk-main-<名前> となる
# （例: /dev/disk/by-partlabel/disk-main-luks）。導入手順と initrd の設定はこの名前を参照する。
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
      description = "初期化する導入先ディスク。導入時に既存の内容はすべて消去される。";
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
            # 初期化時にのみ参照する。pkgs/provision が nixos-anywhere の
            # --disk-encryption-keys で導入先の /tmp に一時的に配置する。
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
