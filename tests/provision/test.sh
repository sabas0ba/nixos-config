# agentbox-x86-64-pc（x86_64）の導入を、Secure Boot（Setup Mode）と TPM2 を備えた QEMU の VM で行う。
#
# 1. 作業ツリーを .work/provision-test/src に複製し、複製側の modules/common/ssh-keys.nix に
#    検証用の公開鍵を加える（元の作業ツリーは変更しない）。
# 2. 複製から導入用起動媒体（ISO）をビルドし、NVMe ディスク・TPM2・Setup Mode の UEFI を
#    持つ VM で起動する。
# 3. 複製の `provision` を実行する。電源断の後、ISO を外した VM を起動して初回解除と
#    TPM2 への鍵登録まで進める。
# 4. 導入結果（Secure Boot、LUKS の鍵スロット、sshd、initrd の SSH）を確かめ、再起動して
#    TPM2 による自動解除で起動することを確かめる。
#
# KVM が使える場合は使い、使えない場合は TCG（ソフトウェアエミュレーション）で動かす。

top="$(git rev-parse --show-toplevel 2>/dev/null)" || {
  echo "nixos-config の作業ツリー内で実行する" >&2
  exit 1
}
base="$top/.work/provision-test"
src="$base/src"
vm="$base/vm"
ssh_port="${TEST_SSH_PORT:-10022}"
initrd_port="${TEST_INITRD_PORT:-12222}"

log() {
  printf '\n[test-provision] %s\n' "$*" >&2
}

rm -rf "$base"
mkdir -p "$src" "$vm"

log "作業ツリーを複製する"
git -C "$top" ls-files -z --cached --others --exclude-standard |
  tar -C "$top" --null -T - -cf - | tar -C "$src" -xf -
git -C "$src" init -q
ssh-keygen -q -t ed25519 -N '' -C test-provision -f "$vm/id_ed25519"
sed -i "s|^\]$|  \"$(cat "$vm/id_ed25519.pub")\"\n]|" "$src/modules/common/ssh-keys.nix"
# 失敗時の調査のため、複製側の導入先ではシリアルコンソールにも起動ログを出す。
sed -i 's|^    ./hardware-configuration.nix$|&\n    { boot.kernelParams = [ "console=ttyS0,115200" "console=tty0" ]; }|' \
  "$src/hosts/agentbox-x86-64-pc/default.nix"
grep -q console=ttyS0 "$src/hosts/agentbox-x86-64-pc/default.nix"
git -C "$src" add -A

log "導入用起動媒体をビルドする"
iso_dir="$(nix build --no-link --print-out-paths "$src#installer-iso")"
iso="$(find "$iso_dir/iso" -name '*.iso' | head -n1)"

printf 'test-luks-passphrase' >"$vm/luks"
printf 'test-user-password' >"$vm/password"
cp "$OVMF_FD/OVMF_VARS.fd" "$vm/OVMF_VARS.fd"
chmod u+w "$vm/OVMF_VARS.fd"
qemu-img create -q -f qcow2 "$vm/disk.qcow2" 32G
mkdir -p "$vm/tpm"

cleanup() {
  if [ -f "$vm/qemu.pid" ]; then kill "$(cat "$vm/qemu.pid")" 2>/dev/null || true; fi
  if [ -f "$vm/swtpm.pid" ]; then kill "$(cat "$vm/swtpm.pid")" 2>/dev/null || true; fi
}
trap cleanup EXIT

accel=tcg,thread=multi
if [ -w /dev/kvm ]; then
  accel=kvm
fi

# $1: 起動ごとの名前（ログファイル名）。以降の引数は QEMU への追加引数。
# 変数 vm_tpm が 0 のときは TPM2 を接続しない。
vm_tpm=1
start_vm() {
  local name="$1"
  shift
  local tpm_args=()
  rm -f "$vm/qemu.pid" "$vm/tpm.sock"
  if [ "$vm_tpm" -eq 1 ]; then
    # swtpm は VM の終了とともに終了するため、起動ごとに開始する（状態は $vm/tpm に残る）。
    swtpm socket --tpm2 --tpmstate dir="$vm/tpm" \
      --ctrl type=unixio,path="$vm/tpm.sock" --daemon --pid file="$vm/swtpm.pid" \
      --log file="$vm/swtpm.log" --flags startup-clear
    # shellcheck disable=SC2054 # QEMU の引数はカンマ区切り
    tpm_args=(-chardev socket,id=chrtpm,path="$vm/tpm.sock"
      -tpmdev emulator,id=tpm0,chardev=chrtpm -device tpm-tis,tpmdev=tpm0)
  fi
  qemu-system-x86_64 \
    -machine q35,smm=on -accel "$accel" -cpu max -smp 4 -m 4096 \
    -global driver=cfi.pflash01,property=secure,value=on \
    -drive if=pflash,format=raw,unit=0,readonly=on,file="$OVMF_FD/OVMF_CODE.fd" \
    -drive if=pflash,format=raw,unit=1,file="$vm/OVMF_VARS.fd" \
    -drive file="$vm/disk.qcow2",if=none,id=nvm,format=qcow2 \
    -device nvme,serial=agentbox0,drive=nvm \
    "${tpm_args[@]}" \
    -netdev user,id=n0,hostfwd=tcp:127.0.0.1:"$ssh_port"-:22,hostfwd=tcp:127.0.0.1:"$initrd_port"-:2222 \
    -device e1000e,netdev=n0 \
    -display none -serial file:"$vm/serial-$name.log" -monitor none \
    -pidfile "$vm/qemu.pid" "$@" &
  qemu_job=$!
}

ssh_test=(ssh -i "$vm/id_ed25519" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10
  -o UserKnownHostsFile="$src/hosts/agentbox-x86-64-pc/ssh_known_hosts" -o StrictHostKeyChecking=yes
  -o HostKeyAlias=agentbox-x86-64-pc -p "$ssh_port" user@127.0.0.1)

# $1: 失敗時に示すシリアルログの名前
wait_ssh() {
  local start
  start=$(date +%s)
  until "${ssh_test[@]}" true 2>/dev/null; do
    if [ $(($(date +%s) - start)) -ge 1800 ]; then
      log "SSH で接続できなかった（$vm/serial-$1.log）"
      exit 1
    fi
    sleep 10
  done
}

poweroff_vm() {
  "${ssh_test[@]}" 'printf "%s\n" test-user-password | sudo -S -p "" systemctl poweroff' || true
  wait "$qemu_job" || true
}

log "起動媒体で VM を起動する（$accel）"
start_vm install -cdrom "$iso" -boot order=d

log "provision を実行する"
(
  cd "$src" || exit 1
  nix run .#provision -- --yes -i "$vm/id_ed25519" \
    --ssh-port "$ssh_port" --initrd-port "$initrd_port" \
    --luks-passphrase-file "$vm/luks" --password-file "$vm/password" \
    agentbox-x86-64-pc 127.0.0.1
) &
provision_job=$!

# provision が電源を切るのを待ち、起動媒体を外して起動し直す。
# provision が先に終了した場合は失敗とする。
while kill -0 "$qemu_job" 2>/dev/null; do
  if ! kill -0 "$provision_job" 2>/dev/null; then
    wait "$provision_job" || true
    log "provision が電源断の前に終了した"
    exit 1
  fi
  sleep 5
done
wait "$qemu_job" || true
log "起動媒体を外して VM を起動する"
start_vm first-boot
wait "$provision_job"

# 以降の接続は、provision が導入時に記録したホスト鍵（ssh_known_hosts）で検証される。
log "導入結果を確かめる"
# shellcheck disable=SC2016 # VM 側のシェルで展開する
"${ssh_test[@]}" 'set -eu
  bootctl status 2>/dev/null | grep -E "Secure Boot: enabled"
  systemctl is-active sshd
  printf "%s\n" test-user-password | sudo -S -p "" systemd-cryptenroll /dev/disk/by-partlabel/disk-main-luks | tee /dev/stderr | grep -q tpm2
  printf "%s\n" test-user-password | sudo -S -p "" systemd-cryptenroll /dev/disk/by-partlabel/disk-main-luks | grep -q recovery
  printf "%s\n" test-user-password | sudo -S -p "" sbctl verify | tee /dev/stderr >"$HOME/sbctl-verify"
  grep -q "systemd-bootx64.efi is signed" "$HOME/sbctl-verify"
  grep -q "nixos-generation-1-.*\.efi is signed" "$HOME/sbctl-verify"'

log "再起動し、TPM2 による自動解除で起動することを確かめる"
poweroff_vm
start_vm tpm-boot
wait_ssh tpm-boot
"${ssh_test[@]}" 'journalctl -b -o cat | grep -E "TPM2|Cryptography Setup for crypted"' || true
poweroff_vm

# Raspberry Pi 5 と同じ、起動のたびに initrd の SSH で解除する経路を確かめる。
# unlock は端末からの入力を前提とするため、script で疑似端末を与えてパスフレーズを送る。
log "TPM2 を外して起動し、unlock で解除できることを確かめる"
vm_tpm=0
start_vm unlock
(
  cd "$src" || exit 1
  { sleep 600; printf '%s\n' test-luks-passphrase; sleep 30; } |
    script -qec "nix run .#unlock -- -i '$vm/id_ed25519' --initrd-port '$initrd_port' agentbox-x86-64-pc 127.0.0.1" /dev/null
) &
unlock_job=$!
wait_ssh unlock
kill "$unlock_job" 2>/dev/null || true
"${ssh_test[@]}" 'journalctl -b -o cat | grep -E "TPM2|Cryptography Setup for crypted"' || true
poweroff_vm

log "成功: agentbox-x86-64-pc の導入、Secure Boot、TPM2 による自動解除、unlock による解除を確認した"
