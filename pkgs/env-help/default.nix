# 本環境の独自コマンド・運用操作・Flake ターゲットをカテゴリ別に列挙する CLI（nix run .#help / env-help）。
{
  writeShellApplication,
  coreutils,
}:
writeShellApplication {
  name = "env-help";
  runtimeInputs = [ coreutils ];
  text = builtins.readFile ./env-help.sh;
  meta.description = "本環境で利用できるコマンド・運用手順・Flake ターゲットの一覧を表示する";
}
