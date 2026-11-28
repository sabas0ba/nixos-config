{ pkgs, ... }:
{
  virtualisation = {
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
        runAsRoot = true;
        swtpm.enable = true;
      };
    };

    # VM への USB デバイスパススルー（シリアル変換器等）を許可する。
    spiceUSBRedirection.enable = true;
  };

  # QEMU/KVM 向け GUI 管理ツール（CLI の virsh と同じ libvirt 基盤を共有する）。
  programs.virt-manager.enable = true;

  # Docker / libvirt / KVM を一般ユーザから操作する権限。
  # なお docker・libvirtd グループは実質的に root 相当の権限を持つ。
  users.users.user.extraGroups = [
    "docker"
    "libvirtd"
    "kvm"
  ];

  environment.systemPackages = with pkgs; [
    qemu
    docker-compose
    podman-compose
  ];
}
