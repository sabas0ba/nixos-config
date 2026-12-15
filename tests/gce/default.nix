# `nix run .#test-gce-image`: agentbox-x86-64-gce のイメージを QEMU の VM で起動して確かめる
# （docs/remote-setup.md「VM での検証」）。
{
  writeShellApplication,
  coreutils,
  findutils,
  git,
  gnutar,
  gzip,
  nix,
  nixos-rebuild,
  openssh,
  OVMF,
  qemu,
}:
writeShellApplication {
  name = "test-gce-image";
  runtimeInputs = [
    coreutils
    findutils
    git
    gnutar
    gzip
    nix
    nixos-rebuild
    openssh
    qemu
  ];
  runtimeEnv.OVMF_FD = "${OVMF.fd}/FV";
  text = builtins.readFile ./test.sh;
  meta.description = "agentbox-x86-64-gce の GCE 取り込み用イメージを 1 GB メモリの VM で起動して検証する";
}
