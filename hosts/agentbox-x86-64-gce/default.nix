# エージェント常駐用の GCE インスタンス（無料枠の e2-micro を想定）。イメージで導入する（docs/gce.md）。
{
  imports = [
    ../../modules/nixos/base.nix
    ../../modules/nixos/gce.nix
    ../../modules/nixos/ssh.nix
  ];

  networking.hostName = "agentbox-x86-64-gce";

  # メモリが 1 GB のため、zram に加えてスワップファイルを置く。
  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = 2048;
    }
  ];
  # イメージのルートには空きがないため、ルートの拡張後に作る。
  systemd.services.mkswap-var-lib-swapfile.after = [ "systemd-growfs-root.service" ];

  system.stateVersion = "26.05";
}
