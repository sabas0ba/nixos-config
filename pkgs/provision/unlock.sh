# 起動途中（initrd）の機器に SSH で接続し、LUKS のパスフレーズを入力する。
# TPM2 を持たないホスト（agentbox-aarch64-rpi5）の起動ごと、または TPM2 による自動解除に
# 失敗した場合に用いる。ホスト鍵は導入時に記録した hosts/<host>/ssh_known_hosts で検証する。

usage() {
  cat <<'USAGE'
使い方:
  unlock [--flake <dir>] [--initrd-port <port>] [-i <file>] <host> <address>
USAGE
}

die() {
  printf 'unlock: %s\n' "$*" >&2
  exit 1
}

flake=""
initrd_port=""
identity=""
positional=()
while [ "$#" -gt 0 ]; do
  case "$1" in
  --flake) flake="$2"; shift 2 ;;
  --initrd-port) initrd_port="$2"; shift 2 ;;
  -i | --identity) identity="$2"; shift 2 ;;
  -h | --help) usage; exit 0 ;;
  -*) die "不明なオプション: $1" ;;
  *) positional+=("$1"); shift ;;
  esac
done
[ "${#positional[@]}" -eq 2 ] || { usage >&2; exit 2; }
host="${positional[0]}"
target="${positional[1]}"

if [ -z "$flake" ]; then
  flake="$(git rev-parse --show-toplevel 2>/dev/null)" || die "--flake を指定するか、nixos-config の作業ツリー内で実行する"
fi
known_hosts="$flake/hosts/$host/ssh_known_hosts"
[ -f "$known_hosts" ] || die "$known_hosts がない（nix run .#provision で導入したホストか確認する）"
if [ -z "$initrd_port" ]; then
  initrd_port="$(nix eval --raw "$flake#nixosConfigurations.$host.config.remoteHost.initrdSshPort")"
fi

ssh_opts=(-o ConnectTimeout=10 -o UserKnownHostsFile="$known_hosts" -o StrictHostKeyChecking=yes
  -o HostKeyAlias="$host-initrd" -o HostKeyAlgorithms=ssh-ed25519 -p "$initrd_port")
if [ -n "$identity" ]; then
  ssh_opts+=(-i "$identity" -o IdentitiesOnly=yes)
fi

printf '%s:%s の initrd を待つ\n' "$target" "$initrd_port" >&2
until ssh -n "${ssh_opts[@]}" -o BatchMode=yes "root@$target" 'ls /run/systemd/ask-password/ask.* >/dev/null 2>&1'; do
  sleep 5
done
exec ssh "${ssh_opts[@]}" -t "root@$target" systemd-tty-ask-password-agent --query
