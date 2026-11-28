{ pkgs, lib, ... }:
{
  virtualisation = {
    # rootful daemon。パスワードなしでの root 昇格を防ぐため docker グループは付与せず、
    # 利用時は sudo docker（日常の非特権用途は rootless Podman）とする。
    docker.enable = true;

    podman = {
      enable = true;
      # Docker と共存させるため dockerCompat は既定 (false) のままにする。
      defaultNetwork.settings.dns_enabled = true;
    };

    libvirtd = {
      enable = true;
      qemu = {
        package = pkgs.qemu_kvm;
        runAsRoot = false;
        swtpm.enable = true;
      };
    };

    # SUID root ラッパーの導入を避けるため既定では無効とする。
    # VM へ USB デバイスをパススルーする用途ではホスト側で true に上書きする。
    spiceUSBRedirection.enable = lib.mkDefault false;
  };

  # QEMU/KVM 向け GUI 管理ツール（非特権利用は qemu:///session、system 接続時は polkit 認証）。
  programs.virt-manager.enable = true;

  # 非特権の KVM 仮想化支援（/dev/kvm）のみ許可する。
  # docker・libvirtd グループは実質 root 相当のため付与しない。
  users.users.user.extraGroups = [ "kvm" ];

  environment.systemPackages = with pkgs; [
    qemu
    docker-compose
    podman-compose
  ];
}
