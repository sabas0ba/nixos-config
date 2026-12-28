# YubiKey PIV（age-plugin-yubikey）を用いた任意データの暗号化・復旧および sops 連携 CLI。
# 詳細な運用・復旧手順は docs/yubikey-vault.md を参照。

usage() {
  cat <<'USAGE'
使い方:
  yk-vault [共通オプション] <subcommand> ...
  yk-vault pack       [-r <rcpt>]... [-R <file>]... [-C <dir>] [-f] -o <archive.tar.zst.age|-> [--] <path>...
  yk-vault unpack     [-i <identity>]... [-d <dir>] [--] <archive.tar.zst.age|->
  yk-vault encrypt    [-r <rcpt>]... [-R <file>]... [-a] [-f] [-o <file.age|->] [--] [<file|->]
  yk-vault decrypt    [-i <identity>]... [-f] [-o <file|->] [--] <file.age|->
  yk-vault sops       [-r <rcpt>]... [-R <file>]... [--identity <file>]... [--] <sops-args>...
  yk-vault rekey      [-r <rcpt>]... [-R <file>]... [-i <identity>]... [--] <file>...
  yk-vault recipients [-r <rcpt>]... [-R <file>]...

概要:
  pack        ファイル・ディレクトリ群を tar + zstd + age で一括暗号化する（YubiKey 未接続で実行可）
  unpack      アーカイブを復号・展開する（-d 省略時は $XDG_RUNTIME_DIR 配下の tmpfs へ 0700 で展開）
  encrypt     単一ファイルまたは標準入力を age で暗号化する
  decrypt     単一 .age ファイルを復号する（-o 省略時は $XDG_RUNTIME_DIR 配下の tmpfs へ出力）
  sops        登録済み recipient と接続中 YubiKey の identity を設定して sops を呼び出す
  rekey       recipient 一覧の更新後に既存の .age アーカイブ・単一ファイル・SOPS ファイルを再暗号化する
  recipients  現在有効な暗号化先 recipient（公開鍵）一覧を表示する

共通オプション:
  -r, --recipient <age1...>       暗号化先 recipient を明示指定する（複数指定可）
  -R, --recipients-file <file>    暗号化先 recipient 一覧ファイルを明示指定する（複数指定可）
  -i, --identity <file>           復号に用いる age identity ファイルを明示指定する（sops サブコマンド内では sops の -i と区別するため --identity を使用）
USAGE
}

die() {
  printf 'yk-vault: %s\n' "$*" >&2
  exit 1
}

work_dir=""
tmp_outputs=()

cleanup() {
  local f
  if [ "${#tmp_outputs[@]}" -gt 0 ]; then
    for f in "${tmp_outputs[@]}"; do
      if [ -n "$f" ] && [ -e "$f" ]; then
        rm -f "$f"
      fi
    done
  fi
  if [ -n "$work_dir" ] && [ -d "$work_dir" ]; then
    rm -rf "$work_dir"
  fi
}
trap cleanup EXIT

ensure_work_dir() {
  if [ -n "$work_dir" ]; then
    return 0
  fi
  local base=""
  if [ -n "${XDG_RUNTIME_DIR:-}" ] && [ -d "$XDG_RUNTIME_DIR" ] && [ -w "$XDG_RUNTIME_DIR" ]; then
    base="$XDG_RUNTIME_DIR"
  elif [ -d "/run/user/$(id -u)" ] && [ -w "/run/user/$(id -u)" ]; then
    base="/run/user/$(id -u)"
  else
    base="${TMPDIR:-/tmp}"
  fi
  work_dir="$(umask 077 && mktemp -d "$base/yk-vault-work.XXXXXX")"
}

resolve_runtime_dir() {
  if [ -n "${XDG_RUNTIME_DIR:-}" ] && [ -d "$XDG_RUNTIME_DIR" ] && [ -w "$XDG_RUNTIME_DIR" ]; then
    printf '%s/yk-vault\n' "$XDG_RUNTIME_DIR"
    return 0
  fi
  local fallback
  fallback="/run/user/$(id -u)"
  if [ -d "$fallback" ] && [ -w "$fallback" ]; then
    printf '%s/yk-vault\n' "$fallback"
    return 0
  fi
  die "XDG_RUNTIME_DIR（tmpfs）が利用できないため、平文の出力先（-d または -o）を明示指定してください"
}

make_atomic_tmp() {
  local target="$1"
  local dir base tmp
  dir="$(dirname "$target")"
  base="$(basename "$target")"
  [ -d "$dir" ] || die "出力先ディレクトリが存在しません: $dir"
  tmp="$(umask 077 && mktemp "$dir/.${base}.yk-vault.XXXXXX")"
  tmp_outputs+=("$tmp")
  printf '%s\n' "$tmp"
}

cli_recipients=()
cli_recipient_files=()
resolved_recipients=()

parse_recipient_stream() {
  local line
  while IFS= read -r line; do
    case "$line" in
    age1*)
      resolved_recipients+=("$line")
      ;;
    *)
      die "不正な age recipient です: $line"
      ;;
    esac
  done < <(sed -e 's/#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e '/^$/d')
}

collect_recipients() {
  local allow_empty="${1:-0}"
  resolved_recipients=()
  local raw_list=()
  local f r

  if [ "${#cli_recipients[@]}" -gt 0 ] || [ "${#cli_recipient_files[@]}" -gt 0 ]; then
    if [ "${#cli_recipients[@]}" -gt 0 ]; then
      parse_recipient_stream < <(printf '%s\n' "${cli_recipients[@]}")
    fi
    if [ "${#cli_recipient_files[@]}" -gt 0 ]; then
      for f in "${cli_recipient_files[@]}"; do
        [ -f "$f" ] || die "recipient ファイルが見つかりません: $f"
        parse_recipient_stream <"$f"
      done
    fi
  elif [ -n "${YK_VAULT_RECIPIENTS:-}" ] || [ -n "${YK_VAULT_RECIPIENTS_FILE:-}" ]; then
    if [ -n "${YK_VAULT_RECIPIENTS:-}" ]; then
      parse_recipient_stream < <(printf '%s\n' "$YK_VAULT_RECIPIENTS" | tr ', ' '\n')
    fi
    if [ -n "${YK_VAULT_RECIPIENTS_FILE:-}" ]; then
      [ -f "$YK_VAULT_RECIPIENTS_FILE" ] || die "YK_VAULT_RECIPIENTS_FILE が見つかりません: $YK_VAULT_RECIPIENTS_FILE"
      parse_recipient_stream <"$YK_VAULT_RECIPIENTS_FILE"
    fi
  else
    if [ -n "${YK_VAULT_DEFAULT_RECIPIENTS_FILE:-}" ] && [ -f "$YK_VAULT_DEFAULT_RECIPIENTS_FILE" ]; then
      parse_recipient_stream <"$YK_VAULT_DEFAULT_RECIPIENTS_FILE"
    fi
    local user_cfg="${XDG_CONFIG_HOME:-${HOME:-}/.config}/yk-vault/recipients"
    if [ -n "${HOME:-}${XDG_CONFIG_HOME:-}" ] && [ -f "$user_cfg" ]; then
      parse_recipient_stream <"$user_cfg"
    fi
  fi

  if [ "${#resolved_recipients[@]}" -gt 0 ]; then
    declare -A seen=()
    for r in "${resolved_recipients[@]}"; do
      if [ -z "${seen[$r]:-}" ]; then
        seen["$r"]=1
        raw_list+=("$r")
      fi
    done
    resolved_recipients=("${raw_list[@]}")
  fi

  if [ "${#resolved_recipients[@]}" -eq 0 ] && [ "$allow_empty" -ne 1 ]; then
    die "暗号化先の recipient が未設定です（modules/common/yubikey-recipients.nix、~/.config/yk-vault/recipients、または -r / -R を設定してください）"
  fi
}

cli_identities=()
age_identity_args=()

prepare_age_identities() {
  age_identity_args=()
  local f
  if [ "${#cli_identities[@]}" -gt 0 ]; then
    for f in "${cli_identities[@]}"; do
      [ -f "$f" ] || die "identity ファイルが見つかりません: $f"
      age_identity_args+=(-i "$f")
    done
    return 0
  fi

  if [ -n "${YK_VAULT_IDENTITY_FILE:-}" ]; then
    [ -f "$YK_VAULT_IDENTITY_FILE" ] || die "YK_VAULT_IDENTITY_FILE が見つかりません: $YK_VAULT_IDENTITY_FILE"
    age_identity_args=(-i "$YK_VAULT_IDENTITY_FILE")
    return 0
  fi

  ensure_work_dir
  local id_file="$work_dir/yubikey-identities.txt"
  if ! (umask 077 && age-plugin-yubikey --identity >"$id_file"); then
    die "YubiKey から identity を取得できません（YubiKey の接続と pcscd の稼働を確認してください）"
  fi
  if ! grep -q '^AGE-PLUGIN-YUBIKEY-' "$id_file"; then
    die "接続中の YubiKey に age 用の PIV 鍵が見つかりません（age-plugin-yubikey --list で確認してください）"
  fi
  age_identity_args=(-i "$id_file")
}

prepare_sops_identity_env() {
  local f
  if [ "${#cli_identities[@]}" -gt 0 ]; then
    if [ "${#cli_identities[@]}" -eq 1 ]; then
      [ -f "${cli_identities[0]}" ] || die "identity ファイルが見つかりません: ${cli_identities[0]}"
      export SOPS_AGE_KEY_FILE="${cli_identities[0]}"
    else
      ensure_work_dir
      local combined="$work_dir/sops-identities.txt"
      (umask 077 && : >"$combined")
      for f in "${cli_identities[@]}"; do
        [ -f "$f" ] || die "identity ファイルが見つかりません: $f"
        cat "$f" >>"$combined"
        printf '\n' >>"$combined"
      done
      export SOPS_AGE_KEY_FILE="$combined"
    fi
    return 0
  fi

  if [ -n "${YK_VAULT_IDENTITY_FILE:-}" ]; then
    [ -f "$YK_VAULT_IDENTITY_FILE" ] || die "YK_VAULT_IDENTITY_FILE が見つかりません: $YK_VAULT_IDENTITY_FILE"
    export SOPS_AGE_KEY_FILE="$YK_VAULT_IDENTITY_FILE"
    return 0
  fi

  if [ -z "${SOPS_AGE_KEY:-}" ] && [ -z "${SOPS_AGE_KEY_FILE:-}" ] && [ -z "${SOPS_AGE_KEY_CMD:-}" ]; then
    export SOPS_AGE_KEY_CMD="age-plugin-yubikey --identity"
  fi
}

join_by_comma() {
  local IFS=","
  printf '%s' "$*"
}

find_sops_config() {
  local dir="$1"
  dir="$(cd "$dir" && pwd)"
  while true; do
    if [ -f "$dir/.sops.yaml" ] || [ -f "$dir/.sops.yml" ]; then
      return 0
    fi
    if [ "$dir" = "/" ]; then
      return 1
    fi
    dir="$(dirname "$dir")"
  done
}

validate_relative_member_path() {
  local p="$1"
  case "$p" in
  /*)
    die "アーカイブ対象に絶対パスは指定できません（-C <dir> を使用してください）: $p"
    ;;
  .. | ../?* | ?*/.. | ?*/../?*)
    die "アーカイブ対象に '..' を含むパスは指定できません（-C <dir> を使用してください）: $p"
    ;;
  esac
}

cmd_recipients() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
    -r | --recipient)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      cli_recipients+=("$2")
      shift 2
      ;;
    -R | --recipients-file)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      cli_recipient_files+=("$2")
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      die "recipients: 不明な引数です: $1"
      ;;
    esac
  done
  collect_recipients 0
  printf '%s\n' "${resolved_recipients[@]}"
}

cmd_pack() {
  local out=""
  local chdir=""
  local force=0
  local paths=()

  while [ "$#" -gt 0 ]; do
    case "$1" in
    -r | --recipient)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      cli_recipients+=("$2")
      shift 2
      ;;
    -R | --recipients-file)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      cli_recipient_files+=("$2")
      shift 2
      ;;
    -o | --output)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      out="$2"
      shift 2
      ;;
    -C | --directory)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      chdir="$2"
      shift 2
      ;;
    -f | --force)
      force=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    --)
      shift
      paths+=("$@")
      break
      ;;
    -*)
      die "pack: 不明なオプションです: $1"
      ;;
    *)
      paths+=("$1")
      shift
      ;;
    esac
  done

  [ -n "$out" ] || die "pack: -o <archive.tar.zst.age> を指定してください"
  [ "${#paths[@]}" -gt 0 ] || die "pack: アーカイブ対象のパスを 1 つ以上指定してください"

  if [ -n "$chdir" ]; then
    [ -d "$chdir" ] || die "pack: 基準ディレクトリが存在しません: $chdir"
  fi

  local p check_path
  for p in "${paths[@]}"; do
    validate_relative_member_path "$p"
    if [ -n "$chdir" ]; then
      check_path="$chdir/$p"
    else
      check_path="$p"
    fi
    if [ ! -e "$check_path" ] && [ ! -L "$check_path" ]; then
      die "pack: 対象パスが見つかりません: $check_path"
    fi
  done

  collect_recipients 0
  local rcpt_args=()
  local r
  for r in "${resolved_recipients[@]}"; do
    rcpt_args+=(-r "$r")
  done

  local tar_args=(--create --zstd)
  if [ -n "$chdir" ]; then
    tar_args+=(-C "$chdir")
  fi

  if [ "$out" = "-" ]; then
    [ ! -t 1 ] || die "pack: 標準出力が端末です（ファイルへリダイレクトするか -o <file> を指定してください）"
    tar "${tar_args[@]}" -- "${paths[@]}" | age "${rcpt_args[@]}"
  else
    if [ -e "$out" ] && [ "$force" -ne 1 ]; then
      die "pack: 出力先が既に存在します（上書きする場合は -f を指定してください）: $out"
    fi
    local tmp_out
    tmp_out="$(make_atomic_tmp "$out")"
    tar "${tar_args[@]}" -- "${paths[@]}" | age "${rcpt_args[@]}" >"$tmp_out"
    mv -f "$tmp_out" "$out"
  fi
}

cmd_unpack() {
  local dest_dir=""
  local positional=()

  while [ "$#" -gt 0 ]; do
    case "$1" in
    -i | --identity)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      cli_identities+=("$2")
      shift 2
      ;;
    -d | --directory)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      dest_dir="$2"
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    --)
      shift
      positional+=("$@")
      break
      ;;
    -?*)
      die "unpack: 不明なオプションです: $1"
      ;;
    *)
      positional+=("$1")
      shift
      ;;
    esac
  done

  [ "${#positional[@]}" -eq 1 ] || die "unpack: 対象のアーカイブを 1 つ指定してください"
  local archive="${positional[0]}"
  if [ "$archive" != "-" ]; then
    [ -f "$archive" ] || die "unpack: アーカイブが見つかりません: $archive"
  fi

  prepare_age_identities

  local auto_created=0
  if [ -z "$dest_dir" ]; then
    local runtime_base
    runtime_base="$(resolve_runtime_dir)"
    install -d -m 700 "$runtime_base"
    dest_dir="$(umask 077 && mktemp -d "$runtime_base/unpack.XXXXXX")"
    auto_created=1
  else
    mkdir -p "$dest_dir"
  fi

  if ! age --decrypt "${age_identity_args[@]}" -- "$archive" |
    tar --extract --zstd -C "$dest_dir" --no-same-owner --no-same-permissions --delay-directory-restore; then
    if [ "$auto_created" -eq 1 ]; then
      rm -rf "$dest_dir"
    fi
    die "unpack: 復号または展開に失敗しました"
  fi

  printf '%s\n' "$dest_dir"
}

cmd_encrypt() {
  local out=""
  local armor=0
  local force=0
  local positional=()

  while [ "$#" -gt 0 ]; do
    case "$1" in
    -r | --recipient)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      cli_recipients+=("$2")
      shift 2
      ;;
    -R | --recipients-file)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      cli_recipient_files+=("$2")
      shift 2
      ;;
    -o | --output)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      out="$2"
      shift 2
      ;;
    -a | --armor)
      armor=1
      shift
      ;;
    -f | --force)
      force=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    --)
      shift
      positional+=("$@")
      break
      ;;
    -?*)
      die "encrypt: 不明なオプションです: $1"
      ;;
    *)
      positional+=("$1")
      shift
      ;;
    esac
  done

  [ "${#positional[@]}" -le 1 ] || die "encrypt: 入力ファイルは 1 つまでです（複数ファイルは pack を使用してください）"
  local input="${positional[0]:--}"

  if [ "$input" != "-" ]; then
    [ -f "$input" ] || die "encrypt: 入力ファイルが見つかりません: $input"
    if [ -z "$out" ]; then
      out="${input}.age"
    fi
  elif [ -z "$out" ]; then
    out="-"
  fi

  collect_recipients 0
  local age_args=()
  if [ "$armor" -eq 1 ]; then
    age_args+=(-a)
  fi
  local r
  for r in "${resolved_recipients[@]}"; do
    age_args+=(-r "$r")
  done

  if [ "$out" = "-" ]; then
    if [ "$armor" -eq 0 ] && [ -t 1 ]; then
      die "encrypt: バイナリ出力先は端末にできません（-a を付けるか -o <file> を指定してください）"
    fi
    age "${age_args[@]}" -- "$input"
  else
    if [ -e "$out" ] && [ "$force" -ne 1 ]; then
      die "encrypt: 出力先が既に存在します（上書きする場合は -f を指定してください）: $out"
    fi
    local tmp_out
    tmp_out="$(make_atomic_tmp "$out")"
    age "${age_args[@]}" -- "$input" >"$tmp_out"
    mv -f "$tmp_out" "$out"
  fi
}

cmd_decrypt() {
  local out=""
  local force=0
  local positional=()

  while [ "$#" -gt 0 ]; do
    case "$1" in
    -i | --identity)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      cli_identities+=("$2")
      shift 2
      ;;
    -o | --output)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      out="$2"
      shift 2
      ;;
    -f | --force)
      force=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    --)
      shift
      positional+=("$@")
      break
      ;;
    -?*)
      die "decrypt: 不明なオプションです: $1"
      ;;
    *)
      positional+=("$1")
      shift
      ;;
    esac
  done

  [ "${#positional[@]}" -eq 1 ] || die "decrypt: 対象ファイルを 1 つ指定してください"
  local input="${positional[0]}"
  if [ "$input" != "-" ]; then
    [ -f "$input" ] || die "decrypt: 入力ファイルが見つかりません: $input"
  fi

  prepare_age_identities

  if [ -z "$out" ]; then
    local runtime_base auto_dir out_name
    runtime_base="$(resolve_runtime_dir)"
    install -d -m 700 "$runtime_base"
    auto_dir="$(umask 077 && mktemp -d "$runtime_base/decrypt.XXXXXX")"
    if [ "$input" = "-" ]; then
      out_name="plaintext"
    else
      out_name="$(basename "$input")"
      out_name="${out_name%.age}"
      [ -n "$out_name" ] || out_name="plaintext"
    fi
    out="$auto_dir/$out_name"
    if ! (umask 077 && age --decrypt "${age_identity_args[@]}" -- "$input" >"$out"); then
      rm -rf "$auto_dir"
      die "decrypt: 復号に失敗しました"
    fi
    printf '%s\n' "$out"
    return 0
  fi

  if [ "$out" = "-" ]; then
    age --decrypt "${age_identity_args[@]}" -- "$input"
  else
    if [ -e "$out" ] && [ "$force" -ne 1 ]; then
      die "decrypt: 出力先が既に存在します（上書きする場合は -f を指定してください）: $out"
    fi
    local tmp_out
    tmp_out="$(make_atomic_tmp "$out")"
    age --decrypt "${age_identity_args[@]}" -- "$input" >"$tmp_out"
    mv -f "$tmp_out" "$out"
  fi
}

cmd_sops() {
  local sops_args=()
  local has_custom_config=0

  while [ "$#" -gt 0 ]; do
    case "$1" in
    -r | --recipient)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      cli_recipients+=("$2")
      shift 2
      ;;
    -R | --recipients-file)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      cli_recipient_files+=("$2")
      shift 2
      ;;
    --identity)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      cli_identities+=("$2")
      shift 2
      ;;
    --)
      shift
      sops_args+=("$@")
      break
      ;;
    *)
      sops_args+=("$1")
      shift
      ;;
    esac
  done

  [ "${#sops_args[@]}" -gt 0 ] || die "sops: sops へ渡す引数を指定してください"

  local arg
  for arg in "${sops_args[@]}"; do
    case "$arg" in
    --config | --config=*)
      has_custom_config=1
      ;;
    esac
  done

  if [ "${#cli_recipients[@]}" -gt 0 ] || [ "${#cli_recipient_files[@]}" -gt 0 ]; then
    collect_recipients 0
    SOPS_AGE_RECIPIENTS="$(join_by_comma "${resolved_recipients[@]}")"
    export SOPS_AGE_RECIPIENTS
  elif [ -z "${SOPS_AGE_RECIPIENTS:-}" ] && [ "$has_custom_config" -eq 0 ] && ! find_sops_config "."; then
    collect_recipients 1
    if [ "${#resolved_recipients[@]}" -gt 0 ]; then
      SOPS_AGE_RECIPIENTS="$(join_by_comma "${resolved_recipients[@]}")"
      export SOPS_AGE_RECIPIENTS
    fi
  fi

  prepare_sops_identity_env
  sops "${sops_args[@]}"
}

is_age_file() {
  local file="$1"
  local header
  header="$(head -c 64 "$file" | tr -d '\0' || true)"
  case "$header" in
  age-encryption.org/v1* | "-----BEGIN AGE ENCRYPTED FILE-----"*)
    return 0
    ;;
  *)
    return 1
    ;;
  esac
}

is_armored_age_file() {
  local file="$1"
  local header
  header="$(head -c 64 "$file" | tr -d '\0' || true)"
  case "$header" in
  "-----BEGIN AGE ENCRYPTED FILE-----"*)
    return 0
    ;;
  *)
    return 1
    ;;
  esac
}

cmd_rekey() {
  local files=()

  while [ "$#" -gt 0 ]; do
    case "$1" in
    -r | --recipient)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      cli_recipients+=("$2")
      shift 2
      ;;
    -R | --recipients-file)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      cli_recipient_files+=("$2")
      shift 2
      ;;
    -i | --identity)
      [ "$#" -ge 2 ] || die "$1 には値が必要です"
      cli_identities+=("$2")
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    --)
      shift
      files+=("$@")
      break
      ;;
    -*)
      die "rekey: 不明なオプションです: $1"
      ;;
    *)
      files+=("$1")
      shift
      ;;
    esac
  done

  [ "${#files[@]}" -gt 0 ] || die "rekey: 再暗号化する対象ファイルを 1 つ以上指定してください"

  local explicit_recipients=0
  if [ "${#cli_recipients[@]}" -gt 0 ] || [ "${#cli_recipient_files[@]}" -gt 0 ] ||
    [ -n "${YK_VAULT_RECIPIENTS:-}" ] || [ -n "${YK_VAULT_RECIPIENTS_FILE:-}" ]; then
    explicit_recipients=1
  fi

  local f
  for f in "${files[@]}"; do
    [ -f "$f" ] || die "rekey: ファイルが見つかりません: $f"
  done

  local has_age=0
  local has_sops_without_cfg=0
  for f in "${files[@]}"; do
    if is_age_file "$f"; then
      has_age=1
    elif [ "$explicit_recipients" -eq 1 ] || ! find_sops_config "$(dirname "$f")"; then
      has_sops_without_cfg=1
    fi
  done

  if [ "$has_age" -eq 1 ] || [ "$has_sops_without_cfg" -eq 1 ]; then
    collect_recipients 0
  fi

  local rcpt_args=()
  local r
  if [ "${#resolved_recipients[@]}" -gt 0 ]; then
    for r in "${resolved_recipients[@]}"; do
      rcpt_args+=(-r "$r")
    done
  fi

  if [ "$has_age" -eq 1 ]; then
    prepare_age_identities
  fi

  local tmp_sops_cfg=""
  if [ "$has_sops_without_cfg" -eq 1 ]; then
    ensure_work_dir
    tmp_sops_cfg="$work_dir/sops-rekey.yaml"
    (
      umask 077
      printf 'creation_rules:\n  - age: "%s"\n' "$(join_by_comma "${resolved_recipients[@]}")" >"$tmp_sops_cfg"
    )
  fi

  for f in "${files[@]}"; do
    if is_age_file "$f"; then
      local armor_args=()
      if is_armored_age_file "$f"; then
        armor_args=(-a)
      fi
      local tmp_out
      tmp_out="$(make_atomic_tmp "$f")"
      chmod --reference="$f" "$tmp_out"
      age --decrypt "${age_identity_args[@]}" -- "$f" | age "${armor_args[@]}" "${rcpt_args[@]}" >"$tmp_out"
      mv -f "$tmp_out" "$f"
    else
      prepare_sops_identity_env
      if [ "$explicit_recipients" -eq 1 ] || ! find_sops_config "$(dirname "$f")"; then
        sops --config "$tmp_sops_cfg" updatekeys --yes "$f"
      else
        sops updatekeys --yes "$f"
      fi
    fi
  done
}

while [ "$#" -gt 0 ]; do
  case "$1" in
  -r | --recipient)
    [ "$#" -ge 2 ] || die "$1 には値が必要です"
    cli_recipients+=("$2")
    shift 2
    ;;
  -R | --recipients-file)
    [ "$#" -ge 2 ] || die "$1 には値が必要です"
    cli_recipient_files+=("$2")
    shift 2
    ;;
  -i | --identity)
    [ "$#" -ge 2 ] || die "$1 には値が必要です"
    cli_identities+=("$2")
    shift 2
    ;;
  -h | --help)
    usage
    exit 0
    ;;
  --)
    shift
    break
    ;;
  -*)
    die "不明な共通オプションです: $1（yk-vault --help を参照してください）"
    ;;
  *)
    break
    ;;
  esac
done

[ "$#" -gt 0 ] || {
  usage >&2
  exit 2
}

subcmd="$1"
shift

case "$subcmd" in
pack) cmd_pack "$@" ;;
unpack) cmd_unpack "$@" ;;
encrypt) cmd_encrypt "$@" ;;
decrypt) cmd_decrypt "$@" ;;
sops) cmd_sops "$@" ;;
rekey) cmd_rekey "$@" ;;
recipients) cmd_recipients "$@" ;;
help)
  usage
  exit 0
  ;;
*)
  die "不明なサブコマンドです: $subcmd（yk-vault --help を参照してください）"
  ;;
esac
