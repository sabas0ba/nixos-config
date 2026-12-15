# エージェント常駐用の GCE インスタンス（x86_64、Google Cloud 無料枠の e2-micro を想定）。
# `nix build .#gce-image` で作ったイメージを Cloud Storage 経由で取り込み、そのイメージから
# インスタンスを作る（docs/remote-setup.md）。ディスクは暗号化しない（GCE の既定の保存時暗号化のみ）。
{
  imports = [
    ../../modules/nixos/base.nix
    ../../modules/nixos/gce.nix
    ../../modules/nixos/ssh.nix
  ];

  networking.hostName = "agentbox-x86-64-gce";

  # e2-micro のメモリは 1 GB のため、zram（base.nix）に加えてディスク上のスワップを置く。
  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = 2048;
    }
  ];
  # イメージのルートには空きがほとんどないため、初回起動時はルートをディスク全体へ広げてから
  # スワップファイルを作る。
  systemd.services.mkswap-var-lib-swapfile.after = [ "systemd-growfs-root.service" ];

  system.stateVersion = "26.05";
}
