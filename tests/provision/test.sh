# provision による導入を QEMU の VM で通しで行う。引数で対象を選ぶ。
#
#   agentbox-x86-64-pc（既定）: Secure Boot（Setup Mode）と TPM2 を持つ VM。署名付き起動、
#     TPM2 による自動解除、TPM2 を外した起動での unlock を確かめる。
#   agentbox-aarch64-vm: virt マシン（UEFI、TPM2 なし）。initrd の SSH による初回解除と、
#     再起動後の unlock を確かめる。
#
# 1. 作業ツリーを .work/provision-test/src に複製し、複製側にだけ検証用の公開鍵を加える。
# 2. 複製から ISO をビルドし、NVMe を持つ VM で起動する。
# 3. provision を実行し、電源断の後は ISO を外して起動し、初回解除（x86_64 は TPM2 への鍵登録まで）を進める。
# 4. 導入結果を確かめ、再起動して解除の経路を確かめる。
# 5. 起動済みの状態で provision --resume を再実行し、解除を省いて完了すること、
#    鍵スロットが重複しないこと（x86_64）を確かめる。
#
# 実行環境は x86_64-linux（apps は x86_64-linux のみ定義）。aarch64 の構成は binfmt などの
# aarch64 のビルド環境でビルドする。VM と実行環境のアーキテクチャが同じで KVM があれば使い、
# なければ TCG で動かす。

host="${1:-agentbox-x86-64-pc}"
case "$host" in
agentbox-x86-64-pc) arch=x86_64 ;;
agentbox-aarch64-vm) arch=aarch64 ;;
*)
  echo "対象のホストは agentbox-x86-64-pc または agentbox-aarch64-vm" >&2
  exit 2
  ;;
esac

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
if [ "$host" = agentbox-x86-64-pc ]; then
  # 調査用に、複製側の導入先ではシリアルコンソールにも起動ログを出す（aarch64-vm は構成に含む）。
  sed -i 's|^    ./hardware-configuration.nix$|&\n    { boot.kernelParams = [ "console=ttyS0,115200" "console=tty0" ]; }|' \
    "$src/hosts/agentbox-x86-64-pc/default.nix"
  grep -q console=ttyS0 "$src/hosts/agentbox-x86-64-pc/default.nix"
fi
git -C "$src" add -A

log "導入用起動媒体をビルドする（$arch）"
iso_dir="$(nix build --no-link --print-out-paths "$src#packages.$arch-linux.installer-iso")"
iso="$(find "$iso_dir/iso" -name '*.iso' | head -n1)"

printf 'test-luks-passphrase' >"$vm/luks"
printf 'test-user-password' >"$vm/password"
if [ "$arch" = x86_64 ]; then
  cp "$OVMF_FD/OVMF_VARS.fd" "$vm/vars.fd"
else
  cp "$QEMU_FIRMWARE/edk2-arm-vars.fd" "$vm/vars.fd"
fi
chmod u+w "$vm/vars.fd"
qemu-img create -q -f qcow2 "$vm/disk.qcow2" 32G
mkdir -p "$vm/tpm"

cleanup() {
  if [ -f "$vm/qemu.pid" ]; then kill "$(cat "$vm/qemu.pid")" 2>/dev/null || true; fi
  if [ -f "$vm/swtpm.pid" ]; then kill "$(cat "$vm/swtpm.pid")" 2>/dev/null || true; fi
}
trap cleanup EXIT

accel=tcg,thread=multi
if [ "$(uname -m)" = "$arch" ] && [ -w /dev/kvm ]; then
  accel=kvm
fi

# $1: 起動ごとの名前（ログファイル名）。$2 が cdrom なら起動媒体を接続する。
# vm_tpm が 0 なら TPM2 を接続しない（aarch64 では常に 0）。
vm_tpm=1
if [ "$arch" = aarch64 ]; then
  vm_tpm=0
fi
start_vm() {
  local name="$1" media="${2:-}"
  local tpm_args=() machine_args=() cd_args=()
  rm -f "$vm/qemu.pid" "$vm/tpm.sock"
  if [ "$vm_tpm" -eq 1 ]; then
    # swtpm は VM とともに終了するため起動ごとに開始する（状態は $vm/tpm に残る）。
    swtpm socket --tpm2 --tpmstate dir="$vm/tpm" \
      --ctrl type=unixio,path="$vm/tpm.sock" --daemon --pid file="$vm/swtpm.pid" \
      --log file="$vm/swtpm.log" --flags startup-clear
    # shellcheck disable=SC2054 # QEMU の引数はカンマ区切り
    tpm_args=(-chardev socket,id=chrtpm,path="$vm/tpm.sock"
      -tpmdev emulator,id=tpm0,chardev=chrtpm -device tpm-tis,tpmdev=tpm0)
  fi
  if [ "$arch" = x86_64 ]; then
    # shellcheck disable=SC2054 # QEMU の引数はカンマ区切り
    machine_args=(qemu-system-x86_64 -machine q35,smm=on
      -global driver=cfi.pflash01,property=secure,value=on
      -drive if=pflash,format=raw,unit=0,readonly=on,file="$OVMF_FD/OVMF_CODE.fd"
      -device e1000e,netdev=n0)
  else
    # GICv3 のみの実機の KVM でも動くよう、GIC は使える最新の版にする。
    # shellcheck disable=SC2054 # QEMU の引数はカンマ区切り
    machine_args=(qemu-system-aarch64 -machine virt,gic-version=max
      -drive if=pflash,format=raw,unit=0,readonly=on,file="$QEMU_FIRMWARE/edk2-aarch64-code.fd"
      -device virtio-net-pci,netdev=n0)
  fi
  if [ "$media" = cdrom ] && [ "$arch" = x86_64 ]; then
    cd_args=(-cdrom "$iso" -boot order=d)
  elif [ "$media" = cdrom ]; then
    # virt マシンは IDE がないため SCSI の CD-ROM にする。ディスクが空の間は CD-ROM から起動する。
    # shellcheck disable=SC2054 # QEMU の引数はカンマ区切り
    cd_args=(-drive file="$iso",if=none,id=cd,media=cdrom,readonly=on,format=raw
      -device virtio-scsi-pci,id=scsi0 -device scsi-cd,drive=cd,bus=scsi0.0)
  fi
  "${machine_args[@]}" \
    -accel "$accel" -cpu max -smp 4 -m 4096 \
    -drive if=pflash,format=raw,unit=1,file="$vm/vars.fd" \
    -drive file="$vm/disk.qcow2",if=none,id=nvm,format=qcow2 \
    -device nvme,serial=agentbox0,drive=nvm \
    "${tpm_args[@]}" "${cd_args[@]}" \
    -netdev user,id=n0,hostfwd=tcp:127.0.0.1:"$ssh_port"-:22,hostfwd=tcp:127.0.0.1:"$initrd_port"-:2222 \
    -display none -serial file:"$vm/serial-$name.log" -monitor none \
    -pidfile "$vm/qemu.pid" &
  qemu_job=$!
}

ssh_test=(ssh -i "$vm/id_ed25519" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10
  -o UserKnownHostsFile="$src/hosts/$host/ssh_known_hosts" -o StrictHostKeyChecking=yes
  -o HostKeyAlias="$host" -p "$ssh_port" user@127.0.0.1)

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
start_vm install cdrom

log "provision を実行する"
(
  cd "$src" || exit 1
  nix run .#provision -- --yes -i "$vm/id_ed25519" \
    --ssh-port "$ssh_port" --initrd-port "$initrd_port" \
    --luks-passphrase-file "$vm/luks" --password-file "$vm/password" \
    "$host" 127.0.0.1
) &
provision_job=$!

# provision による電源断を待ち、起動媒体を外して起動し直す。provision が先に終われば失敗。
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

# 以降は provision が記録したホスト鍵（ssh_known_hosts）で検証する。
log "導入結果を確かめる"
if [ "$host" = agentbox-x86-64-pc ]; then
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
else
  # agentbox-aarch64-rpi5 と共通の部分（FIRMWARE、initrd の SSH ホスト鍵、LUKS + btrfs、鍵スロット）。
  # shellcheck disable=SC2016 # VM 側のシェルで展開する
  "${ssh_test[@]}" 'set -eu
    test "$(uname -m)" = aarch64
    systemctl is-active sshd
    findmnt -no FSTYPE /boot/firmware | grep -qx vfat
    findmnt -no SOURCE / | grep -q /dev/mapper/crypted
    printf "%s\n" test-user-password | sudo -S -p "" test -f /boot/firmware/nixos-initrd-ssh/ssh_host_ed25519_key
    printf "%s\n" test-user-password | sudo -S -p "" systemd-cryptenroll /dev/disk/by-partlabel/disk-main-luks | tee /dev/stderr >"$HOME/cryptenroll"
    grep -q password "$HOME/cryptenroll"
    if grep -q tpm2 "$HOME/cryptenroll"; then exit 1; fi'
fi

log "起動済みの状態で provision --resume を再実行する"
(
  cd "$src" || exit 1
  nix run .#provision -- --resume -i "$vm/id_ed25519" \
    --ssh-port "$ssh_port" --initrd-port "$initrd_port" \
    --luks-passphrase-file "$vm/luks" --password-file "$vm/password" \
    "$host" 127.0.0.1
)
if [ "$host" = agentbox-x86-64-pc ]; then
  # shellcheck disable=SC2016 # VM 側のシェルで展開する
  "${ssh_test[@]}" 'set -eu
    printf "%s\n" test-user-password | sudo -S -p "" systemd-cryptenroll /dev/disk/by-partlabel/disk-main-luks | tee "$HOME/slots" >&2
    [ "$(grep -cw recovery "$HOME/slots")" -eq 1 ]
    [ "$(grep -cw tpm2 "$HOME/slots")" -eq 1 ]'
fi
poweroff_vm

# Raspberry Pi 5 と同じ initrd の SSH による解除経路を確かめる。
# unlock は端末入力を前提とするため、script で疑似端末を与える。入力は FIFO で渡し、
# 端末の出力（unlock-tty.log）にパスフレーズの入力欄が出てから送る。
log "TPM2 なしで起動し、unlock で解除できることを確かめる"
vm_tpm=0
start_vm unlock
initrd_test=(ssh -n -i "$vm/id_ed25519" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10
  -o UserKnownHostsFile="$src/hosts/$host/ssh_known_hosts" -o StrictHostKeyChecking=yes
  -o HostKeyAlias="$host-initrd" -p "$initrd_port" root@127.0.0.1)
start=$(date +%s)
until "${initrd_test[@]}" 'ls /run/systemd/ask-password/ask.*' >/dev/null 2>&1; do
  if [ $(($(date +%s) - start)) -ge 1800 ]; then
    log "initrd がパスフレーズの入力を待たなかった（$vm/serial-unlock.log）"
    exit 1
  fi
  sleep 10
done
mkfifo "$vm/unlock.in"
(
  cd "$src" || exit 1
  script -qfec "nix run .#unlock -- -i '$vm/id_ed25519' --initrd-port '$initrd_port' '$host' 127.0.0.1" \
    "$vm/unlock-tty.log" <"$vm/unlock.in"
) &
unlock_job=$!
# 書き込み側を開いたままにし、script が入力の終端で終わらないようにする。
exec 3>"$vm/unlock.in"
start=$(date +%s)
until grep -qi passphrase "$vm/unlock-tty.log" 2>/dev/null; do
  if [ $(($(date +%s) - start)) -ge 600 ]; then
    log "unlock がパスフレーズの入力欄を出さなかった（$vm/unlock-tty.log）"
    exit 1
  fi
  sleep 2
done
printf '%s\n' test-luks-passphrase >&3
wait_ssh unlock
exec 3>&-
kill "$unlock_job" 2>/dev/null || true
"${ssh_test[@]}" 'journalctl -b -o cat | grep -E "TPM2|Cryptography Setup for crypted"' || true
poweroff_vm

if [ "$host" = agentbox-x86-64-pc ]; then
  log "成功: agentbox-x86-64-pc の導入、Secure Boot、TPM2 による自動解除、--resume の再実行、unlock による解除を確認した"
else
  log "成功: agentbox-aarch64-vm の導入、initrd の SSH による初回解除、--resume の再実行、unlock による解除を確認した"
fi
