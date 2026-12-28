# nix run .#vm-screenshot -- <host> [output.png]: ホスト VM のデスクトップ画面を PNG として撮影する（docs/vm.md）。
{
  writeShellApplication,
  coreutils,
  git,
  gnugrep,
  jq,
  nix,
  procps,
  socat,
}:
writeShellApplication {
  name = "vm-screenshot";
  runtimeInputs = [
    coreutils
    git
    gnugrep
    jq
    nix
    procps
    socat
  ];
  text = builtins.readFile ./vm-screenshot.sh;
  meta.description = "ホスト構成の VM（稼働中または単発ヘッドレス起動）から画面スクリーンショットを取得する";
}
