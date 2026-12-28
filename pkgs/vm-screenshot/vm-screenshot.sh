# ホスト VM（e14 / gmp2 / o25l）の画面スクリーンショットを QMP screendump で PNG 保存する。
#
# 1. 対象ホストの QMP ソケットがすでに応答する場合は、稼働中 VM の現在画面をそのまま撮影する。
# 2. 未起動の場合は一時ディスク・QMP ソケット・シリアルソケットを使ってヘッドレス起動し、
#    GNOME Shell と拡張機能の有効化完了を確認後、Overview を閉じて撮影し、VM と一時状態を消去する。

usage() {
  cat >&2 <<'EOF'
使い方: nix run .#vm-screenshot -- <host> [output.png]
  <host>       デスクトップホスト名（e14 | gmp2 | o25l）
  [output.png] 保存先パス（省略時は .work/vm/<host>.png）
EOF
}

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  usage
  exit 2
fi

host="$1"
case "$host" in
  e14 | gmp2 | o25l) ;;
  -h | --help)
    usage
    exit 0
    ;;
  *)
    printf '未対応のホスト: %s（e14, gmp2, o25l のいずれかを指定）\n' "$host" >&2
    exit 2
    ;;
esac

top="$(git rev-parse --show-toplevel 2>/dev/null || true)"
if [ -n "$top" ] && [ -f "$top/flake.nix" ] && [ -d "$top/hosts/$host" ]; then
  vm_dir="$top/.work/vm"
else
  printf 'nixos-config の作業ツリー内で実行してください\n' >&2
  exit 1
fi

out_path="${2:-$vm_dir/$host.png}"
mkdir -p "$vm_dir" "$(dirname "$out_path")"
out_abs="$(realpath -m "$out_path")"

log() {
  printf '[vm-screenshot] %s\n' "$*" >&2
}

# QMP UNIX ソケットへ 1 コマンド送信し、イベント行を読み飛ばして応答 JSON を返す。
qmp_call() {
  local sock="$1"
  local payload="$2"
  local qmp_in qmp_out qmp_pid line resp=""

  coproc QMP_PROC { socat - "UNIX-CONNECT:$sock" 2>/dev/null; }
  qmp_out="${QMP_PROC[0]}"
  qmp_in="${QMP_PROC[1]}"
  # shellcheck disable=SC2154 # coproc QMP_PROC が QMP_PROC_PID を自動定義する
  qmp_pid="$QMP_PROC_PID"

  if ! IFS= read -r -t 5 -u "$qmp_out" line; then
    kill "$qmp_pid" 2>/dev/null || true
    wait "$qmp_pid" 2>/dev/null || true
    return 1
  fi

  printf '%s\n' '{"execute":"qmp_capabilities"}' >&"$qmp_in"
  while IFS= read -r -t 5 -u "$qmp_out" line; do
    if printf '%s\n' "$line" | jq -e 'has("return")' >/dev/null 2>&1; then
      break
    fi
  done

  printf '%s\n' "$payload" >&"$qmp_in"
  while IFS= read -r -t 30 -u "$qmp_out" line; do
    if printf '%s\n' "$line" | jq -e 'has("return") or has("error")' >/dev/null 2>&1; then
      resp="$line"
      break
    fi
  done

  exec {qmp_in}>&-
  wait "$qmp_pid" 2>/dev/null || true

  if [ -z "$resp" ] || printf '%s\n' "$resp" | jq -e 'has("error")' >/dev/null 2>&1; then
    return 1
  fi
  printf '%s\n' "$resp"
}

qmp_screendump() {
  local sock="$1"
  local dest="$2"
  local cmd
  cmd="$(jq -cn --arg f "$dest" '{"execute":"screendump","arguments":{"filename":$f,"format":"png"}}')"
  qmp_call "$sock" "$cmd" >/dev/null
}

live_qmp="${VM_QMP_SOCKET:-$vm_dir/$host.qmp}"
if [ -S "$live_qmp" ] && qmp_call "$live_qmp" '{"execute":"query-status"}' >/dev/null 2>&1; then
  log "稼働中の $host VM（$live_qmp）から撮影する"
  qmp_screendump "$live_qmp" "$out_abs"
  log "保存完了: $out_abs"
  printf '%s\n' "$out_abs"
  exit 0
fi

tmp_dir="$(mktemp -d "$vm_dir/screenshot-$host.XXXXXX")"
qemu_pid=""

cleanup() {
  if [ -n "$qemu_pid" ] && kill -0 "$qemu_pid" 2>/dev/null; then
    kill "$qemu_pid" 2>/dev/null || true
    wait "$qemu_pid" 2>/dev/null || true
  fi
  rm -rf "$tmp_dir"
}
trap cleanup EXIT INT TERM

log "$host の VM をビルドする"
vm_pkg="$(nix build --no-link --print-out-paths "$top#nixosConfigurations.$host.config.system.build.vm")"

qmp_sock="$tmp_dir/qmp.sock"
serial_log="$tmp_dir/serial.log"
shared_dir="$tmp_dir/shared"
mkdir -p "$shared_dir"

# modules/nixos/vm-variant.nix の vm-shared-hook.service から自動起動され、
# GNOME Shell と全拡張機能の有効化完了を確認したら /tmp/shared/ready を作成する。
cat >"$shared_dir/vm-hook" <<'EOF'
#!/bin/sh
set -eu
export PATH="/run/wrappers/bin:/run/current-system/sw/bin:$PATH"
export LC_ALL=C
export XDG_RUNTIME_DIR=/run/user/1000
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus

touch /tmp/shared/alive
while :; do
  if [ -S /run/user/1000/bus ] && pgrep -u user -f gnome-shell >/dev/null 2>&1; then
    all_ok=1
    for ext in \
      dash-to-dock@micxgx.gmail.com \
      system-monitor@gnome-shell-extensions.gcampax.github.com \
      tiling-assistant@leleat-on-github; do
      if ! gnome-extensions info "$ext" 2>/dev/null | grep -Eq 'State: (ACTIVE|ENABLED)'; then
        all_ok=0
        break
      fi
    done
    if [ "$all_ok" -eq 1 ]; then
      touch /tmp/shared/ready
      exit 0
    fi
  fi
  sleep 2
done
EOF
chmod 0755 "$shared_dir/vm-hook"

log "$host の VM を一時ディスクでヘッドレス起動する"
NIX_DISK_IMAGE="$tmp_dir/disk.qcow2" \
  SHARED_DIR="$shared_dir" \
  QEMU_NET_OPTS="restrict=on" \
  "$vm_pkg/bin/run-$host-vm" \
  -display none \
  -vga none \
  -device virtio-vga,xres=1280,yres=800 \
  -qmp "unix:$qmp_sock,server=on,wait=off" \
  -serial "file:$serial_log" \
  >"$tmp_dir/qemu.log" 2>&1 &
qemu_pid=$!

timeout_sec="${VM_SCREENSHOT_TIMEOUT:-300}"
elapsed=0
next_report=15

until [ -f "$shared_dir/ready" ]; do
  if ! kill -0 "$qemu_pid" 2>/dev/null; then
    log "VM が異常終了した:"
    cat "$tmp_dir/qemu.log" >&2 || true
    tail -n 30 "$serial_log" >&2 || true
    exit 1
  fi
  if [ "$elapsed" -ge "$timeout_sec" ]; then
    log "タイムアウト（${timeout_sec}s）: GNOME デスクトップの起動を確認できなかった"
    tail -n 30 "$serial_log" >&2 || true
    exit 1
  fi
  if [ "$elapsed" -ge "$next_report" ]; then
    if [ -f "$shared_dir/alive" ]; then
      log "multi-user.target 到達済み・GNOME 拡張の有効化待機中（経過 ${elapsed}s）"
    else
      log "ゲスト OS ブート中（経過 ${elapsed}s）"
    fi
    next_report=$(( next_report + 15 ))
  fi
  sleep 2
  elapsed=$(( elapsed + 2 ))
done

log "GNOME Shell と拡張機能の有効化を確認。Welcome ダイアログと Overview を閉じて撮影する"
sleep 3
qmp_call "$qmp_sock" '{"execute":"send-key","arguments":{"keys":[{"type":"qcode","data":"esc"}]}}' >/dev/null
sleep 1
qmp_call "$qmp_sock" '{"execute":"send-key","arguments":{"keys":[{"type":"qcode","data":"meta_l"}]}}' >/dev/null
sleep 1
qmp_screendump "$qmp_sock" "$out_abs"

qmp_call "$qmp_sock" '{"execute":"quit"}' >/dev/null 2>&1 || true
wait "$qemu_pid" 2>/dev/null || true
qemu_pid=""

log "保存完了: $out_abs"
printf '%s\n' "$out_abs"
