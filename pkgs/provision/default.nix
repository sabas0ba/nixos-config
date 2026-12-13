# `nix run .#provision` / `nix run .#unlock` の実体（docs/remote-setup.md）。
{
  lib,
  writeShellApplication,
  coreutils,
  git,
  gnused,
  jq,
  mkpasswd,
  nix,
  nixos-anywhere,
  openssh,
}:
let
  runtimeInputs = [
    coreutils
    git
    gnused
    jq
    mkpasswd
    nix
    nixos-anywhere
    openssh
  ];
in
{
  provision = writeShellApplication {
    name = "provision";
    inherit runtimeInputs;
    text = builtins.readFile ./provision.sh;
    meta.description = "導入用起動媒体で起動した機器へ nixosConfigurations.<host> を導入する";
  };

  unlock = writeShellApplication {
    name = "unlock";
    runtimeInputs = lib.subtractLists [ mkpasswd nixos-anywhere ] runtimeInputs;
    text = builtins.readFile ./unlock.sh;
    meta.description = "起動途中の機器へ SSH で接続し、LUKS のパスフレーズを入力する";
  };
}
