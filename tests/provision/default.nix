# `nix run .#test-provision`: pkgs/provision による導入を QEMU の VM で通しで確かめる
# （docs/remote-setup.md「VM での検証」）。
{
  writeShellApplication,
  coreutils,
  findutils,
  git,
  gnutar,
  nix,
  openssh,
  OVMFFull,
  qemu,
  swtpm,
  util-linux,
}:
writeShellApplication {
  name = "test-provision";
  runtimeInputs = [
    coreutils
    findutils
    git
    gnutar
    nix
    openssh
    qemu
    swtpm
    util-linux
  ];
  runtimeEnv.OVMF_FD = "${OVMFFull.fd}/FV";
  text = builtins.readFile ./test.sh;
  meta.description = "nix run .#provision による agentbox-x86-64-pc の導入を VM で検証する";
}
