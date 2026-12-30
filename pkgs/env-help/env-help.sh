# 本環境（nixos-config）で利用できる独自コマンド・運用操作・Flake ターゲットの一覧表示 CLI。

usage() {
  cat <<'USAGE'
使い方:
  env-help [--no-color] [<category>...]
  env-help --list

カテゴリ（省略時はすべて表示）:
  vault   YubiKey PIV（age-plugin-yubikey）による暗号化・復旧・SOPS 管理
  ssh     オンデマンド sshd 開閉・LAN ホスト間 SSH / RDP・Tailscale 外向き接続
  flake   構成の検証（nix flake check）・整形・適用（nixos-rebuild）・世代確認
  apps    Flake apps（nix run .#...）および検証用 VM・コンテナ・導入イメージ
  virt    コンテナ・仮想化の権限境界（rootless Podman / sudo docker / QEMU）
  agents  Coding agent CLI・導入用 bootstrap シェル・ドキュメント参照先
  all     すべてのカテゴリを表示する

オプション:
  -l, --list      カテゴリ名の一覧のみを表示する
      --no-color  ANSI カラー出力を無効化する（パイプ出力・NO_COLOR 設定時も自動無効）
  -h, --help      この使い方を表示する
USAGE
}

die() {
  printf 'env-help: %s\n' "$*" >&2
  exit 1
}

bold=""
cyan=""
dim=""
reset=""

setup_colors() {
  local force_no_color="$1"
  if [ "$force_no_color" -eq 0 ] && [ -z "${NO_COLOR:-}" ] && [ -t 1 ]; then
    bold=$'\033[1m'
    cyan=$'\033[1;36m'
    dim=$'\033[2m'
    reset=$'\033[0m'
  fi
}

section() {
  printf '%s[%s] %s%s\n' "$cyan" "$1" "$2" "$reset"
}

item() {
  printf '  %s%-52s%s %s\n' "$bold" "$1" "$reset" "$2"
}

note() {
  printf '  %s%s%s\n' "$dim" "$1" "$reset"
}

print_vault() {
  section "vault" "YubiKey 暗号化・復旧・SOPS（docs/yubikey-vault.md）"
  item "yk-vault pack -C <dir> -o <out.tar.zst.age> <path>..." "複数ファイル・ディレクトリを一括暗号化（YubiKey 不要）"
  item "yk-vault unpack <archive.tar.zst.age>" "tmpfs（\$XDG_RUNTIME_DIR/yk-vault/）へ 0700 で復号・展開"
  item "yk-vault unpack -d <dir> <archive.tar.zst.age>" "指定ディレクトリへ復号・展開"
  item "yk-vault encrypt [-a] [-o <out.age>] <file|->" "単一ファイル・標準入力を暗号化（-a で PEM アーマー）"
  item "yk-vault decrypt [-o <file|->] <file.age>" "単一 .age を復号（-o 省略時は tmpfs、-o - で標準出力）"
  item "yk-vault sops <file.yaml>" "登録済み recipient と YubiKey で SOPS ファイルを編集"
  item "yk-vault sops --encrypt -i <file.yaml>" "平文の構造化ファイルをインプレース暗号化"
  item "yk-vault sops --decrypt <file.yaml>" "SOPS ファイルを標準出力へ復号"
  item "yk-vault rekey <file>..." "recipient 更新後に .age / SOPS ファイルを一括再暗号化"
  item "yk-vault recipients" "現在有効な暗号化先 recipient（公開鍵）一覧を表示"
  item "age-plugin-yubikey --list / ykman piv info" "接続中 YubiKey の age 用 PIV スロットと状態を確認"
}

print_ssh() {
  section "ssh" "オンデマンド SSH・LAN ホスト接続・RDP・Tailscale（docs/setup.md）"
  item "sudo systemctl start sshd" "受け側: sshd を起動し TCP 22 を開放（プロンプトに [SSHD:ON]）"
  item "sudo systemctl stop sshd" "受け側: sshd を停止し TCP 22 を遮断（再起動時も自動で閉じる）"
  item "ssh o25l  /  ssh e14  /  ssh gmp2" "接続元: mDNS + ~/.ssh/id_ed25519_remote で LAN 内ホストへ接続"
  item "rsync -avz <src> <host>:<dst>" "接続元: ホスト間でファイルを転送"
  item "sshfs <host>:/archive ~/mnt" "接続元: リモートディレクトリをマウント"
  item "rdp-share on [--view-only]  /  rdp-share off" "受け側: 一時証明書・ワンタイム PW で RDP 開閉（終了・再起動で機密消去）"
  item "remmina" "接続元: SSH トンネル内蔵プロファイルで RDP 接続（127.0.0.1:3389）"
  item "ssh -N -L 13389:127.0.0.1:3389 <host>" "接続元: 手動トンネルで RDP を localhost:13389 へ転送（FW 3389 開放不要）"
  item "gnome-connections rdp://127.0.0.1:13389" "接続元: GNOME Connections から手動トンネル経由で RDP 接続"
  item "sudo tailscale up  /  sudo tailscale down" "Tailscale 外向き接続の開始・切断（タグなし Owner ログイン・着信 FW 非開放）"
  item "tailscale status" "Tailnet 接続状態と MagicDNS ピア一覧を確認"
}

print_flake() {
  section "flake" "NixOS 構成の検証・整形・適用（AGENTS.md / docs/setup.md）"
  item "nix flake check" "構成評価・nixfmt・statix・deadnix・gitleaks・テストを一括実行"
  item "nix fmt" "リポジトリ内の Nix ファイルを RFC 166 形式で整形"
  item "sudo nixos-rebuild boot --flake .#<host>" "次回起動世代を作成（デスクトップ変更時は boot + 再起動）"
  item "sudo nixos-rebuild switch --flake .#<host>" "構成を即時適用（ヘッドレス環境または TTY から実行）"
  item "nixos-rebuild list-generations" "世代一覧を確認（適用中は readlink -f /run/current-system）"
  note "※ 新規ファイル追加時は Flake 評価前に git add が必要。nixos-rebuild build は世代を作らない。"
}

print_apps() {
  section "apps" "Flake Apps・VM / コンテナ検証・リモート導入（docs/vm.md / remote-setup.md / gce.md）"
  item "nix run .#help" "この一覧を表示（未適用環境からも実行可）"
  item "nix run .#yk-vault -- <subcmd> ..." "未適用環境で YubiKey 暗号化・復旧 CLI を単体実行"
  item "nix run .#vm-o25l  /  .#vm-e14  /  .#vm-gmp2" "実ホスト構成を QEMU VM として起動（状態は .work/vm/）"
  item "nix run .#vm-screenshot -- <host> [output.png]" "ホスト VM（稼働中または単発起動）の画面を PNG 撮影"
  item "nix run .#provision -- <host> <address>" "導入用起動媒体で起動した機器へ構成をリモート導入"
  item "nix run .#unlock -- <host> <address>" "起動途中（initrd SSH）の機器へ接続し LUKS を解除"
  item "nix run .#test-provision" "Secure Boot + TPM2 付き VM でリモート導入を通し検証"
  item "nix run .#test-gce-image" "GCE 用イメージの起動・SSH・更新を 1 GiB VM で検証"
  item "nix build -L .#vm-e2e  /  .#vm-desktop-e2e" "2 VM 通信 E2E テスト / GNOME デスクトップ画面 E2E テスト"
  item "nix build .#container-home" "ユーザ環境（home/user.nix）検証用 OCI イメージを生成"
  item "nix build .#installer-iso  /  .#gce-image" "x86_64 導入用 ISO / GCE 取り込み用イメージを生成"
}

print_virt() {
  section "virt" "コンテナ・仮想化の権限境界（modules/nixos/virtualisation.nix）"
  item "podman run --rm -it <image>" "日常の非特権コンテナ実行（rootless Podman）"
  item "sudo docker ps  /  sudo docker run ..." "rootful Docker デーモン操作（docker グループ非付与）"
  item "virt-manager" "QEMU/KVM GUI 管理（非特権は qemu:///session を使用）"
}

print_agents() {
  section "agents" "Coding Agents・作業シェル・ドキュメント（docs/index.md）"
  item "claude  /  codex  /  agy" "Coding agent CLI（telemetry 無効化・共通 AGENTS.md 適用済み）"
  item "nix develop" "検証ツール（nixfmt / statix / deadnix / gitleaks）シェル"
  item "nix develop .#bootstrap" "新規ホスト導入前の作業シェル（agents・chrome・yk-vault 入り）"
  note "ドキュメント（リポジトリ内 docs/）: index.md, setup.md, yubikey-vault.md, remote-setup.md, gce.md, gaming.md, vm.md"
}

no_color=0
list_only=0
categories=()

while [ "$#" -gt 0 ]; do
  case "$1" in
  -l | --list)
    list_only=1
    shift
    ;;
  --no-color)
    no_color=1
    shift
    ;;
  -h | --help)
    usage
    exit 0
    ;;
  --)
    shift
    categories+=("$@")
    break
    ;;
  -*)
    die "不明なオプションです: $1（env-help --help を参照してください）"
    ;;
  *)
    categories+=("$1")
    shift
    ;;
  esac
done

all_categories=(vault ssh flake apps virt agents)

if [ "$list_only" -eq 1 ]; then
  printf '%s\n' "${all_categories[@]}"
  exit 0
fi

if [ "${#categories[@]}" -eq 0 ]; then
  categories=("${all_categories[@]}")
fi

expanded=()
for c in "${categories[@]}"; do
  case "$c" in
  all)
    expanded+=("${all_categories[@]}")
    ;;
  vault | ssh | flake | apps | virt | agents)
    expanded+=("$c")
    ;;
  *)
    die "不明なカテゴリです: $c（利用可能: ${all_categories[*]} all）"
    ;;
  esac
done

setup_colors "$no_color"

first=1
for c in "${expanded[@]}"; do
  if [ "$first" -eq 0 ]; then
    printf '\n'
  fi
  first=0
  case "$c" in
  vault) print_vault ;;
  ssh) print_ssh ;;
  flake) print_flake ;;
  apps) print_apps ;;
  virt) print_virt ;;
  agents) print_agents ;;
  esac
done
