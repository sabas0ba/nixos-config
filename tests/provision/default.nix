# `nix run .#test-provision [-- agentbox-aarch64-vm]`: pkgs/provision による導入を QEMU の VM で通しで確かめる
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
  runtimeEnv = {
    OVMF_FD = "${OVMFFull.fd}/FV";
    # aarch64 の UEFI ファームウェア（edk2-aarch64-code.fd、edk2-arm-vars.fd）。
    QEMU_FIRMWARE = "${qemu}/share/qemu";
  };
  text = builtins.readFile ./test.sh;
  meta.description = "nix run .#provision による agentbox-x86-64-pc / agentbox-aarch64-vm の導入を VM で検証する";
}
