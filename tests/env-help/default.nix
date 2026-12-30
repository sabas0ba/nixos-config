# env-help の出力検証および flake.nix の apps 一覧との同期検査（nix flake check）。
# flake.nix に新しい apps.<system>.<name> を追加した際、env-help 側への記載漏れがあれば検出する。
{
  lib,
  runCommand,
  gnugrep,
  envHelp,
  appNames,
}:
runCommand "check-env-help"
  {
    nativeBuildInputs = [
      gnugrep
      envHelp
    ];
  }
  ''
    set -euo pipefail

    all_out="$(env-help)"
    for cat in vault ssh flake apps virt agents; do
      grep -Fq "[$cat]" <<<"$all_out"
      cat_out="$(env-help "$cat")"
      grep -Fq "[$cat]" <<<"$cat_out"
    done

    # パイプ出力時は ANSI エスケープを含まないこと
    if LC_ALL=C grep -q $'\033' <<<"$all_out"; then
      echo "unexpected ANSI escape in non-tty output" >&2
      exit 1
    fi

    # 不明なカテゴリ指定は失敗すること
    if env-help unknown-category >/dev/null 2>&1; then
      echo "expected failure for unknown category" >&2
      exit 1
    fi

    # SSH / RDP / Tailscale の手順が ssh セクションに含まれていること
    ssh_out="$(env-help ssh)"
    grep -Fq "systemctl start sshd" <<<"$ssh_out"
    grep -Fq "grdctl rdp enable" <<<"$ssh_out"
    grep -Fq "13389:127.0.0.1:3389" <<<"$ssh_out"
    grep -Fq "tailscale up" <<<"$ssh_out"

    # flake.nix の全 apps.<system>.<name>（.#<name>）が apps セクションに記載されていること
    apps_out="$(env-help apps)"
    for app in ${lib.escapeShellArgs appNames}; do
      if ! grep -Fq ".#$app" <<<"$apps_out"; then
        echo "env-help apps section is missing flake app: .#$app" >&2
        exit 1
      fi
    done

    touch "$out"
  ''
