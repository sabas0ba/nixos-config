# agentbox-x86-64-gce のイメージ（gce-image）を QEMU の VM で起動して確かめる。
#
# 1. 作業ツリーを .work/gce-test/src に複製し、複製側にだけ検証用の公開鍵を加える。
# 2. イメージをビルドし、disk.raw を 10 GiB に広げる。
# 3. 2 vCPU・1 GiB メモリ、virtio-scsi、virtio-net、UEFI の VM で起動する。
# 4. シリアル出力のホスト鍵で検証した SSH（root・user）、sshd とファイアウォール、ルートの拡張、
#    スワップ、ゲストエージェントがないことを確かめる。
# 5. 確認用ファイルを加えた構成を nixos-rebuild switch --target-host で適用する。
# 6. 再起動し、新しい世代で起動すること、ホスト鍵が変わらないことを確かめる。
#
# KVM がなければ TCG で動かす。

host=agentbox-x86-64-gce
top="$(git rev-parse --show-toplevel 2>/dev/null)" || {
  echo "nixos-config の作業ツリー内で実行する" >&2
  exit 1
}
base="$top/.work/gce-test"
src="$base/src"
vm="$base/vm"
# 再起動しても QEMU のプロセスは同じため、シリアル出力は 1 つのファイルに続けて記録される。
serial="$vm/serial.log"
ssh_port="${TEST_SSH_PORT:-10422}"

log() {
  printf '\n[test-gce-image] %s\n' "$*" >&2
}

rm -rf "$base"
mkdir -p "$src" "$vm"

log "作業ツリーを複製する"
git -C "$top" ls-files -z --cached --others --exclude-standard |
  tar -C "$top" --null -T - -cf - | tar -C "$src" -xf -
git -C "$src" init -q
ssh-keygen -q -t ecdsa -b 384 -N '' -C test-gce-image -f "$vm/id_ecdsa"
printf '[\n  "%s"\n]\n' "$(cat "$vm/id_ecdsa.pub")" >"$src/modules/common/ssh-keys.nix"
grep -q test-gce-image "$src/modules/common/ssh-keys.nix"
# 本番構成では SSH が tailscale0 のみに限定されていることを先に確認する。
test "$(nix eval --json "$src#nixosConfigurations.$host.config.ssh.firewallInterfaces")" = '["tailscale0"]'
# オフライン QEMU VM には Tailnet が無いため、複製側のみ全 IF で SSH 接続できるよう上書きする。
sed -i 's|^  system.stateVersion = "26.05";$|  ssh.firewallInterfaces = [ ];\n&|' \
  "$src/hosts/$host/default.nix"
git -C "$src" add -A

log "イメージをビルドする"
image_dir="$(nix build --no-link --print-out-paths "$src#packages.x86_64-linux.gce-image")"
tar -C "$vm" -xzf "$image_dir/$host.raw.tar.gz"
log "イメージ: $(du -h "$image_dir/$host.raw.tar.gz" | cut -f1)（圧縮後）、$(du -h --apparent-size "$vm/disk.raw" | cut -f1)（展開後）"
raw_size="$(stat -c %s "$vm/disk.raw")"
test "$raw_size" -gt 0
test "$((raw_size % (1024 * 1024 * 1024)))" -eq 0
qemu-img resize -q -f raw "$vm/disk.raw" 10G
cp "$OVMF_FD/OVMF_VARS.fd" "$vm/vars.fd"
chmod u+w "$vm/vars.fd"

cleanup() {
  if [ -f "$vm/qemu.pid" ]; then kill "$(cat "$vm/qemu.pid")" 2>/dev/null || true; fi
}
trap cleanup EXIT

accel=tcg,thread=multi
if [ "$(uname -m)" = x86_64 ] && [ -w /dev/kvm ]; then
  accel=kvm
fi

start_vm() {
  rm -f "$vm/qemu.pid"
  # shellcheck disable=SC2054 # QEMU の引数はカンマ区切り
  qemu-system-x86_64 -machine q35 -accel "$accel" -cpu max -smp 2 -m 1024 \
    -drive if=pflash,format=raw,unit=0,readonly=on,file="$OVMF_FD/OVMF_CODE.fd" \
    -drive if=pflash,format=raw,unit=1,file="$vm/vars.fd" \
    -device virtio-scsi-pci,id=scsi0 \
    -drive file="$vm/disk.raw",if=none,id=pd,format=raw \
    -device scsi-hd,drive=pd,bus=scsi0.0 \
    -device virtio-net-pci,netdev=n0 \
    -netdev user,id=n0,hostfwd=tcp:127.0.0.1:"$ssh_port"-:22 \
    -display none -serial file:"$serial" -monitor none \
    -pidfile "$vm/qemu.pid" &
  qemu_job=$!
}

# GCE での手順と同じく、シリアル出力から known_hosts を作って検証する。
ssh_opts=(-i "$vm/id_ecdsa" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10
  -o UserKnownHostsFile="$vm/known_hosts" -o StrictHostKeyChecking=yes
  -o HostKeyAlias="$host" -p "$ssh_port")
ssh_root=(ssh "${ssh_opts[@]}" root@127.0.0.1)
ssh_user=(ssh "${ssh_opts[@]}" user@127.0.0.1)

# シリアル出力のホスト公開鍵の行（known_hosts の形）を出力順に表示する。
host_key_lines() {
  grep -ao 'ssh-host-key: .*' "$serial" 2>/dev/null | tr -d '\r' | cut -d' ' -f2- || true
}

# $1: 待つホスト鍵の行数（起動ごとに 1 行以上）。最新の行で known_hosts を作り直し、接続を待つ。
wait_ssh() {
  local start
  start=$(date +%s)
  until [ "$(host_key_lines | wc -l)" -ge "$1" ] &&
    host_key_lines | tail -n1 >"$vm/known_hosts" &&
    "${ssh_root[@]}" true 2>/dev/null; do
    if ! kill -0 "$qemu_job" 2>/dev/null; then
      log "VM が終了した（$serial）"
      exit 1
    fi
    if [ $(($(date +%s) - start)) -ge 1800 ]; then
      log "SSH で接続できなかった（$serial）"
      exit 1
    fi
    sleep 10
  done
}

log "VM を起動する（$accel、2 vCPU、1 GiB）"
start_vm
wait_ssh 1

log "起動結果を確かめる"
# shellcheck disable=SC2016 # VM 側のシェルで展開する
"${ssh_root[@]}" 'set -eu
  test "$(hostname)" = agentbox-x86-64-gce
  bootctl status 2>/dev/null | grep -E "Product: systemd-boot"
  systemctl is-active sshd
  systemctl is-active tailscaled
  sshd -T | grep -ix "passwordauthentication no"
  sshd -T | grep -iEx "permitrootlogin (prohibit-password|without-password)"
  iptables -S nixos-fw-sshd | grep -- "--dport 22 -j ACCEPT"
  test "$(df --output=size -B1G / | tail -n1 | tr -d " ")" -ge 9
  swapon --show=NAME --noheadings | tee /dev/stderr | grep -x /var/lib/swapfile
  swapon --show=NAME --noheadings | grep -q "^/dev/zram"
  if systemctl list-unit-files | grep -i google; then exit 1; fi
  grep -qw console=ttyS0 /proc/cmdline
  free -m
  systemctl --failed --no-legend | tee /dev/stderr | wc -l | grep -x 0'
# shellcheck disable=SC2016 # VM 側のシェルで展開する
"${ssh_user[@]}" 'set -eu
  test "$(id -un)" = user
  if sudo -n true 2>/dev/null; then exit 1; fi'

log "手元でビルドした構成を nixos-rebuild で適用する"
sed -i 's|^  system.stateVersion = "26.05";$|  environment.etc."test-gce-image".text = "switched";\n&|' \
  "$src/hosts/$host/default.nix"
grep -q test-gce-image "$src/hosts/$host/default.nix"
git -C "$src" add -A
NIX_SSHOPTS="${ssh_opts[*]}" nixos-rebuild switch --flake "$src#$host" --target-host root@127.0.0.1
test "$("${ssh_root[@]}" cat /etc/test-gce-image)" = switched

log "再起動して確かめる"
boot_id="$("${ssh_root[@]}" cat /proc/sys/kernel/random/boot_id)"
key_count="$(host_key_lines | wc -l)"
"${ssh_root[@]}" 'systemctl reboot' || true
wait_ssh $((key_count + 1))
test "$("${ssh_root[@]}" cat /proc/sys/kernel/random/boot_id)" != "$boot_id"
# 再起動の前後でホスト鍵が変わらないこと。
test "$(host_key_lines | sort -u | wc -l)" -eq 1
# shellcheck disable=SC2016 # VM 側のシェルで展開する
"${ssh_root[@]}" 'set -eu
  systemctl is-active sshd
  test "$(cat /etc/test-gce-image)" = switched
  test "$(readlink -f /run/booted-system)" = "$(readlink -f /nix/var/nix/profiles/system)"
  free -m'

"${ssh_root[@]}" 'systemctl poweroff' || true
wait "$qemu_job" || true
log "成功: agentbox-x86-64-gce のイメージの起動、公開鍵による SSH 接続、ルートの拡張、スワップ、再起動を確認した"
