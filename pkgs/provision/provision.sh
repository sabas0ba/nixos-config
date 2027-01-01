# 導入用起動媒体で起動した機器へ nixosConfigurations.<host> を導入する（docs/remote-setup.md）。
#
# 秘密情報（LUKS パスフレーズ、user のパスワード）はシェル変数にのみ置き、ホスト鍵を検証する
# 本スクリプトの SSH 接続の標準入力で渡す。ホスト鍵を検証しない nixos-anywhere の接続は、
# 秘密情報を含まないディスク初期化スクリプトと閉包の転送にのみ使う。

usage() {
  cat <<'USAGE'
使い方:
  provision [オプション] <host> <address>
  provision --resume [オプション] <host> <address>

  <host>     nixosConfigurations の名前（例: agentbox-x86-64-pc, agentbox-aarch64-rpi5）
  <address>  導入先の IP アドレスまたはホスト名

既定では、導入用起動媒体で起動した機器に対して、ディスクの初期化、NixOS の導入、
（x86_64 では）Secure Boot 鍵の登録を行い、電源を切る。起動媒体を取り外して電源を
入れた後、LUKS の初回解除と TPM2 への鍵登録まで続けて行う。
--resume は電源を切った後の段階（初回解除以降）だけを行う。

オプション:
  --flake <dir>              nixos-config の作業ツリー（既定: カレントディレクトリの git ルート）
  --ssh-port <port>          導入用起動媒体と導入後の sshd のポート（既定: 22）
  --initrd-port <port>       initrd の SSH のポート（既定: ホスト構成の remoteHost.initrdSshPort）
  -i, --identity <file>      SSH の秘密鍵（既定: ssh-agent と ~/.ssh の既定の鍵）
  --build-on <auto|local|remote>
                             システムのビルド場所（nixos-anywhere に渡す。既定: auto）
  --no-enroll                Secure Boot 鍵の登録を行わない（Setup Mode でない機器向け）
  --luks-passphrase-file <file>
  --password-file <file>     LUKS パスフレーズ、user のパスワードを対話入力の代わりに
                             ファイルから読む（VM での自動検証用）
  --yes                      ディスク消去の確認を省略する（VM での自動検証用）
  -h, --help                 この説明を表示する
USAGE
}

die() {
  printf 'provision: %s\n' "$*" >&2
  exit 1
}

step() {
  printf '\n==> %s\n' "$*" >&2
}

flake=""
ssh_port=22
initrd_port=""
identity=""
build_on="auto"
enroll=1
resume=0
assume_yes=0
luks_file=""
password_file=""
positional=()

while [ "$#" -gt 0 ]; do
  case "$1" in
  --flake) flake="$2"; shift 2 ;;
  --ssh-port) ssh_port="$2"; shift 2 ;;
  --initrd-port) initrd_port="$2"; shift 2 ;;
  -i | --identity) identity="$2"; shift 2 ;;
  --build-on) build_on="$2"; shift 2 ;;
  --no-enroll) enroll=0; shift ;;
  --resume) resume=1; shift ;;
  --luks-passphrase-file) luks_file="$2"; shift 2 ;;
  --password-file) password_file="$2"; shift 2 ;;
  --yes) assume_yes=1; shift ;;
  -h | --help) usage; exit 0 ;;
  -*) die "不明なオプション: $1（--help を参照）" ;;
  *) positional+=("$1"); shift ;;
  esac
done

[ "${#positional[@]}" -eq 2 ] || { usage >&2; exit 2; }
host="${positional[0]}"
target="${positional[1]}"

if [ -z "$flake" ]; then
  flake="$(git rev-parse --show-toplevel 2>/dev/null)" || die "--flake を指定するか、nixos-config の作業ツリー内で実行する"
fi
flake="$(realpath "$flake")"
[ -f "$flake/flake.nix" ] && [ -d "$flake/hosts/$host" ] || die "$flake に hosts/$host がない"

hw_config="$flake/hosts/$host/hardware-configuration.nix"
known_hosts="$flake/hosts/$host/ssh_known_hosts"

# ---- ホスト構成から導入に必要な値を読む --------------------------------------
step "ホスト構成 $host を評価する"
meta="$(nix eval --json "$flake#nixosConfigurations.$host.config" --apply '
  c: {
    system = c.nixpkgs.hostPlatform.system;
    disk = c.agentDisk.device;
    luks = c.agentDisk.luksPartLabel;
    bootMount = c.agentDisk.boot.mountpoint;
    initrdKey = c.remoteHost.initrdHostKeyPath;
    initrdPort = c.remoteHost.initrdSshPort;
    secureBoot = c.boot.lanzaboote.enable or false;
    tpm = builtins.elem "tpm2-device=auto" (c.boot.initrd.luks.devices.crypted.crypttabExtraOpts or [ ]);
  }')"
field() { jq -r ".$1" <<<"$meta"; }
system="$(field system)"
disk="$(field disk)"
luks_dev="$(field luks)"
boot_mount="$(field bootMount)"
initrd_key="$(field initrdKey)"
secure_boot="$(field secureBoot)"
tpm="$(field tpm)"
[ -n "$initrd_port" ] || initrd_port="$(field initrdPort)"

# ---- SSH 接続 ----------------------------------------------------------------
# 起動媒体のホスト鍵は起動ごとに変わるため、初回接続時の鍵を一時ファイルに記録して以降を検証する。
# 導入後と initrd のホスト鍵は導入時に生成して hosts/<host>/ssh_known_hosts に記録し、
# HostKeyAlias で検証する。
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
ssh_base=(-o ConnectTimeout=10 -o ServerAliveInterval=5 -o ServerAliveCountMax=3 -o BatchMode=yes)
if [ -n "$identity" ]; then
  ssh_base+=(-i "$identity" -o IdentitiesOnly=yes)
fi

installer_ssh() {
  ssh "${ssh_base[@]}" -o UserKnownHostsFile="$work/installer_known_hosts" \
    -o StrictHostKeyChecking=accept-new -p "$ssh_port" "root@$target" "$@"
}
initrd_opts() {
  printf '%s\n' -o UserKnownHostsFile="$known_hosts" -o StrictHostKeyChecking=yes \
    -o HostKeyAlias="$host-initrd" -o HostKeyAlgorithms=ecdsa-sha2-nistp384 -p "$initrd_port"
}
# 引数は導入先で実行するコマンド（呼び出し側で展開済み）。
# shellcheck disable=SC2029
initrd_ssh() {
  local opts
  mapfile -t opts < <(initrd_opts)
  ssh "${ssh_base[@]}" "${opts[@]}" "root@$target" "$@"
}
# パスフレーズの入力待ちに、標準入力を端末として渡して応答する。
initrd_ssh_tty() {
  local opts
  mapfile -t opts < <(initrd_opts)
  ssh "${ssh_base[@]}" "${opts[@]}" -tt "root@$target" "$@"
}
system_ssh() {
  ssh "${ssh_base[@]}" -o UserKnownHostsFile="$known_hosts" -o StrictHostKeyChecking=yes \
    -o HostKeyAlias="$host" -o HostKeyAlgorithms=ecdsa-sha2-nistp384 \
    -p "$ssh_port" "user@$target" "$@"
}

# 接続できるまで待つ。対話実行で一定時間つながらない場合は、新しいアドレスを尋ねる。
wait_for() {
  local what="$1"
  shift
  local timeout=600 start answer
  if [ "$assume_yes" -eq 1 ]; then
    timeout=3600
  fi
  start="$(date +%s)"
  until "$@" true >/dev/null 2>&1; do
    if [ $(($(date +%s) - start)) -ge "$timeout" ]; then
      [ "$assume_yes" -ne 1 ] || return 1
      read -r -p "$what（$target）に接続できない。新しいアドレス（空で中止）: " answer </dev/tty
      [ -n "$answer" ] || return 1
      target="$answer"
      start="$(date +%s)"
    fi
    sleep 5
  done
  printf '%s（%s）に接続した\n' "$what" "$target" >&2
}

# ---- 秘密情報の入力 ----------------------------------------------------------
read_secret_twice() {
  local prompt="$1" a b
  while :; do
    IFS= read -rs -p "$prompt: " a </dev/tty
    printf '\n' >&2
    IFS= read -rs -p "$prompt（確認）: " b </dev/tty
    printf '\n' >&2
    if [ -z "$a" ]; then
      printf '空にはできない\n' >&2
    elif [ "$a" != "$b" ]; then
      printf '一致しない\n' >&2
    else
      printf '%s' "$a"
      return
    fi
  done
}

luks_pass=""
read_luks() {
  if [ -n "$luks_file" ]; then
    luks_pass="$(cat "$luks_file")"
  elif [ "$resume" -eq 1 ]; then
    IFS= read -rs -p "LUKS パスフレーズ: " luks_pass </dev/tty
    printf '\n' >&2
  else
    luks_pass="$(read_secret_twice "LUKS パスフレーズ（起動時の解除に使用）")"
  fi
  [ -n "$luks_pass" ] || die "LUKS パスフレーズが空"
}

admin_pass=""
read_admin_pass() {
  if [ -n "$password_file" ]; then
    admin_pass="$(cat "$password_file")"
  elif [ "$resume" -eq 1 ]; then
    IFS= read -rs -p "user の sudo パスワード: " admin_pass </dev/tty
    printf '\n' >&2
  else
    admin_pass="$(read_secret_twice "user のパスワード（sudo に使用）")"
  fi
  [ -n "$admin_pass" ] || die "user のパスワードが空"
}

# ---- 導入（起動媒体で起動した機器に対して） ----------------------------------
install_system() {
  step "導入用起動媒体（root@$target:$ssh_port）を確認する"
  wait_for "導入用起動媒体" installer_ssh || die "root@$target:$ssh_port に接続できない"
  local info
  info="$(installer_ssh "uname -m; . /etc/os-release; echo \"\${VARIANT_ID:-}\"; lsblk -dno SIZE,MODEL $(printf '%q' "$disk") 2>/dev/null || true")" \
    || die "root@$target:$ssh_port に接続できない"
  local arch variant diskinfo
  arch="$(sed -n 1p <<<"$info")"
  variant="$(sed -n 2p <<<"$info")"
  diskinfo="$(sed -n 3p <<<"$info")"
  [ "$variant" = installer ] || die "接続先は導入用起動媒体ではない（VARIANT_ID=$variant）。稼働中のシステムは初期化しない"
  [ "${system%%-*}" = "$arch" ] || die "アーキテクチャが一致しない（構成: $system、接続先: $arch）"
  [ -n "$diskinfo" ] || die "導入先ディスク $disk が見つからない（agentDisk.device を確認する）"

  if [ "$secure_boot" = true ] && [ "$enroll" -eq 1 ]; then
    installer_ssh "sbctl status --json" | jq -e '.setup_mode == true' >/dev/null \
      || die "ファームウェアが Secure Boot の Setup Mode ではない。ファームウェア設定で鍵を消去して Setup Mode にするか、--no-enroll で鍵登録を省略する（docs/remote-setup.md）"
  fi

  printf '\n導入先: %s（%s）\nディスク: %s %s\nこのディスクの内容はすべて消去される。\n' \
    "$target" "$host" "$disk" "$diskinfo" >&2
  if [ "$assume_yes" -ne 1 ]; then
    local answer
    read -r -p "続行する場合はホスト名（$host）を入力: " answer </dev/tty
    [ "$answer" = "$host" ] || die "中止した"
  fi

  read_luks
  read_admin_pass
  local pw_hash
  pw_hash="$(printf '%s\n' "$admin_pass" | mkpasswd -m yescrypt --stdin)"

  local na=(nixos-anywhere --flake "$flake#$host" --target-host "root@$target" -p "$ssh_port" --phases)
  local na_opts=(--build-on "$build_on")
  if [ -n "$identity" ]; then
    na_opts+=(-i "$identity")
  fi

  step "ディスクを初期化する（disko）"
  # 再実行時に、前回の /mnt/var/lib/sbctl への bind mount を外しておく。
  installer_ssh 'umount /var/lib/sbctl 2>/dev/null || true'
  printf '%s' "$luks_pass" | installer_ssh 'umask 077; cat > /tmp/secret.key'
  if ! "${na[@]}" disko "${na_opts[@]}"; then
    installer_ssh 'rm -f /tmp/secret.key' || true
    die "ディスクの初期化に失敗した"
  fi
  installer_ssh 'rm -f /tmp/secret.key'

  # nixos-anywhere の接続はホスト鍵を検証しないため、評価に読み込むファイルはこちらの接続で取得する。
  step "hardware-configuration.nix を生成する"
  installer_ssh 'nixos-generate-config --no-filesystems --root /mnt --show-hardware-config' >"$work/hardware-configuration.nix"
  cp "$work/hardware-configuration.nix" "$hw_config"

  step "ホスト鍵を導入先で生成する"
  installer_ssh "set -eu
    install -d -m 0755 /mnt/etc/ssh
    ssh-keygen -q -t ecdsa -b 384 -N '' -C 'root@$host' -f /mnt/etc/ssh/ssh_host_ecdsa_key
    key=$(printf '%q' "/mnt$boot_mount/$initrd_key")
    mkdir -p \"\$(dirname \"\$key\")\"
    ssh-keygen -q -t ecdsa -b 384 -N '' -C 'root@$host-initrd' -f \"\$key\""
  {
    printf '# nix run .#provision が導入時に記録した %s のホスト公開鍵（HostKeyAlias で参照する）。\n' "$host"
    printf '%s %s\n' "$host" "$(installer_ssh 'cut -d" " -f1,2 /mnt/etc/ssh/ssh_host_ecdsa_key.pub')"
    printf '%s %s\n' "$host-initrd" "$(installer_ssh "cut -d' ' -f1,2 $(printf '%q' "/mnt$boot_mount/$initrd_key.pub")")"
  } >"$known_hosts"
  installer_ssh "rm -f $(printf '%q' "/mnt$boot_mount/$initrd_key.pub")"
  git -C "$flake" add --intent-to-add --force -- "$known_hosts"

  if [ "$secure_boot" = true ]; then
    step "Secure Boot の署名鍵を導入先で生成する"
    installer_ssh 'set -eu
      mkdir -p /mnt/var/lib/sbctl /var/lib/sbctl
      umount /var/lib/sbctl 2>/dev/null || true
      mount --bind /mnt/var/lib/sbctl /var/lib/sbctl
      sbctl create-keys'
  fi

  step "NixOS を導入する"
  "${na[@]}" install "${na_opts[@]}"

  step "user のパスワードを設定する"
  printf 'user:%s\n' "$pw_hash" | installer_ssh 'nixos-enter --root /mnt -c "chpasswd -e"'

  if [ "$secure_boot" = true ] && [ "$enroll" -eq 1 ]; then
    step "Secure Boot の鍵をファームウェアに登録する"
    # オプション ROM 用に Microsoft の鍵も登録し、ファームウェア既定の鍵（dbDefault）も残す。
    # shellcheck disable=SC2016 # 導入先のシェルで展開する
    installer_ssh 'set -eu
      opts=--microsoft
      if ls /sys/firmware/efi/efivars/dbDefault-* >/dev/null 2>&1; then
        opts="$opts --firmware-builtin"
      fi
      sbctl enroll-keys $opts'
  fi

  step "電源を切る"
  installer_ssh 'umount /var/lib/sbctl 2>/dev/null || true; umount -R /mnt; sync; nohup sh -c "sleep 2; poweroff" >/dev/null 2>&1 &'
  printf '\n導入用起動媒体を取り外し、%s の電源を入れる。起動を待って続行する。\n' "$host" >&2
}

# ---- 初回起動（LUKS の解除、TPM2 への鍵登録） ---------------------------------
unlock_initrd() {
  step "initrd の SSH（$target:$initrd_port）を待つ"
  wait_for "initrd" initrd_ssh || die "initrd の SSH に接続できない。アドレスを確認して --resume で再実行する"

  step "LUKS を解除する"
  local i
  for i in $(seq 60); do
    if initrd_ssh 'ls /run/systemd/ask-password/ask.* >/dev/null 2>&1'; then
      break
    fi
    [ "$i" -lt 60 ] || die "initrd がパスフレーズの入力を待っていない"
    sleep 2
  done
  printf '%s\n' "$luks_pass" | initrd_ssh_tty systemd-tty-ask-password-agent --query >/dev/null
}

first_boot() {
  [ -f "$known_hosts" ] || die "$known_hosts がない（導入を先に行う）"
  [ -n "$luks_pass" ] || read_luks

  # --resume で、unlock などにより解除済みの場合は initrd での解除を省く。
  if [ "$resume" -eq 1 ] && system_ssh true >/dev/null 2>&1; then
    printf '%s は起動済みのため、LUKS の解除を省く\n' "$host" >&2
  else
    unlock_initrd
  fi

  step "起動後の SSH（user@$target:$ssh_port）を待つ"
  wait_for "$host" system_ssh || die "$host の SSH に接続できない"

  if [ "$tpm" != true ]; then
    printf '\n%s の導入が完了した。起動のたびに次のコマンドで LUKS を解除する:\n  nix run .#unlock -- %s %s\n' "$host" "$host" "$target" >&2
    return
  fi

  if [ "$secure_boot" = true ]; then
    local sb
    sb="$(system_ssh 'od -An -tu1 -j4 -N1 /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null || true' | tr -d ' ')"
    if [ "$sb" != 1 ]; then
      printf '\nSecure Boot が有効になっていない。TPM2 の鍵は Secure Boot の状態（PCR 7）に結び付けるため、\n' >&2
      printf 'ファームウェア設定で Secure Boot を有効にして起動し、次を実行する（unlock で解除済みでもよい）:\n  nix run .#provision -- --resume %s %s\n' "$host" "$target" >&2
      exit 3
    fi
  fi

  [ -n "$admin_pass" ] || read_admin_pass

  step "回復キーと TPM2 の鍵を LUKS に登録する"
  # 再実行に備え、回復キーは未登録の場合だけ追加し、TPM2 の鍵は既存のものを置き換える。
  # 標準入力の 1 行目は sudo、2 行目は LUKS パスフレーズとして読む。
  # shellcheck disable=SC2016 # 導入先のシェルで展開する
  local enroll='IFS= read -r PASSWORD; export PASSWORD; dev="$1"
    if systemd-cryptenroll "$dev" | grep -qw recovery; then
      echo "回復キーは登録済みのため追加しない" >&2
    else
      echo "回復キー（TPM2 とパスフレーズの両方が使えない場合の解除用。紙などに控え、機器と別に保管する）:" >&2
      systemd-cryptenroll --recovery-key "$dev"
    fi
    systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 --wipe-slot=tpm2 "$dev"'
  # shellcheck disable=SC2029 # 引数は導入先で展開する
  printf '%s\n%s\n' "$admin_pass" "$luks_pass" | system_ssh "sudo -k -S -p '' sh -c '$enroll' sh $(printf '%q' "$luks_dev")"
  printf '\n%s の導入が完了した。以降の起動は TPM2 で自動解除される。\n' "$host" >&2
}

if [ "$resume" -eq 0 ]; then
  install_system
fi
first_boot
