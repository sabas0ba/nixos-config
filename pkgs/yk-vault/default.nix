# YubiKey PIV（age-plugin-yubikey）を用いた任意データの一括暗号化・復旧および sops 連携 CLI（docs/yubikey-vault.md）。
{
  lib,
  writeShellApplication,
  writeText,
  age,
  age-plugin-yubikey,
  coreutils,
  gnugrep,
  gnused,
  gnutar,
  sops,
  zstd,
  defaultRecipients ? import ../../modules/common/yubikey-recipients.nix,
}:
let
  defaultRecipientsFile = writeText "yubikey-recipients" (
    lib.concatMapStrings (r: "${r}\n") defaultRecipients
  );
in
writeShellApplication {
  name = "yk-vault";
  runtimeInputs = [
    age
    age-plugin-yubikey
    coreutils
    gnugrep
    gnused
    gnutar
    sops
    zstd
  ];
  runtimeEnv = {
    YK_VAULT_DEFAULT_RECIPIENTS_FILE = "${defaultRecipientsFile}";
  };
  text = builtins.readFile ./yk-vault.sh;
  meta.description = "YubiKey（age-plugin-yubikey）で任意のファイル群・アーカイブ・SOPS ファイルを暗号化・復旧する";
}
