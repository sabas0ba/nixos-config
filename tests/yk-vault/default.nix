# yk-vault の暗号化・予備鍵復旧・SOPS 連携・鍵ローテーション検証（nix flake check）。
# 1. modules/common/yubikey-recipients.nix に登録された公開鍵が age で有効な recipient として受理されることを検証する。
# 2. 実機 YubiKey の代わりにビルド内で一時生成した age 鍵ペア 3 本（主系・予備・更新後）を用い、
#    秘密鍵文字列をリポジトリ内に一切置かずに全サブコマンドの往復動作を検証する。
{
  lib,
  runCommand,
  age,
  coreutils,
  diffutils,
  gnugrep,
  ykVault,
}:
let
  configuredRecipients = import ../../modules/common/yubikey-recipients.nix;
  ykVaultEmpty = ykVault.override { defaultRecipients = [ ]; };
in
runCommand "check-yk-vault"
  {
    nativeBuildInputs = [
      age
      coreutils
      diffutils
      gnugrep
      ykVaultEmpty
    ];
  }
  ''
    set -euo pipefail

    export HOME="$TMPDIR/home"
    export XDG_CONFIG_HOME="$HOME/.config"
    export XDG_RUNTIME_DIR="$TMPDIR/runtime"
    mkdir -p "$XDG_CONFIG_HOME/yk-vault" "$XDG_RUNTIME_DIR"
    chmod 700 "$XDG_RUNTIME_DIR"

    # --- 0. リポジトリ登録済み recipient（modules/common/yubikey-recipients.nix）の妥当性検証 ---
    configured_count=${toString (builtins.length configuredRecipients)}
    if [ "$configured_count" -gt 0 ]; then
      test "$(${lib.getExe ykVault} recipients | wc -l)" -eq "$configured_count"
      printf 'configured-recipient-probe\n' | ${lib.getExe ykVault} encrypt -o "$TMPDIR/configured-probe.age" -
      test -s "$TMPDIR/configured-probe.age"
    fi

    # --- 1. recipient 未設定時は明確に失敗すること ---
    if yk-vault recipients >/dev/null 2>&1; then
      echo "expected failure when no recipients configured" >&2
      exit 1
    fi

    # --- 2. テスト用鍵ペア（主系・予備・交換用の新鍵）を動的生成 ---
    keys_dir="$TMPDIR/keys"
    mkdir -p "$keys_dir"
    pub_main="$(age-keygen -o "$keys_dir/main.key" 2>&1 | sed -n 's/^Public key: //p')"
    pub_backup="$(age-keygen -o "$keys_dir/backup.key" 2>&1 | sed -n 's/^Public key: //p')"
    pub_new="$(age-keygen -o "$keys_dir/new.key" 2>&1 | sed -n 's/^Public key: //p')"

    cat >"$XDG_CONFIG_HOME/yk-vault/recipients" <<EOF
    # 主系・予備の 2 本を登録（重複行やコメントは無視されること）
    $pub_main # main
    $pub_backup # backup
    $pub_main
    EOF

    test "$(yk-vault recipients | wc -l)" -eq 2

    # --- 3. pack / unpack: 階層ディレクトリ・バイナリの暗号化と主系・予備双方での復旧 ---
    src_dir="$TMPDIR/src"
    mkdir -p "$src_dir/nested"
    printf 'top secret memo\n' >"$src_dir/memo.txt"
    head -c 4096 /dev/urandom >"$src_dir/nested/blob.bin"
    ln -s ../memo.txt "$src_dir/nested/link.txt"

    # 絶対パスや .. を含むアーカイブ対象は拒否されること
    if yk-vault pack -o "$TMPDIR/bad.tar.zst.age" /etc/hosts >/dev/null 2>&1; then
      echo "expected absolute path rejection" >&2
      exit 1
    fi
    if yk-vault pack -o "$TMPDIR/bad.tar.zst.age" ../home >/dev/null 2>&1; then
      echo "expected parent path traversal rejection" >&2
      exit 1
    fi

    # YubiKey 未接続状態でも登録済み公開鍵のみで pack できること
    archive="$TMPDIR/vault.tar.zst.age"
    yk-vault pack -C "$src_dir" -o "$archive" memo.txt nested

    # 既存ファイルへの誤上書き防止（-f 無しでは失敗、-f ありで成功）
    if yk-vault pack -C "$src_dir" -o "$archive" memo.txt nested >/dev/null 2>&1; then
      echo "expected overwrite protection without -f" >&2
      exit 1
    fi
    yk-vault pack -f -C "$src_dir" -o "$archive" memo.txt nested

    # -d 省略時は XDG_RUNTIME_DIR 配下に 0700 ディレクトリを作って展開されること（主系鍵）
    unpacked_main="$(yk-vault unpack -i "$keys_dir/main.key" "$archive")"
    case "$unpacked_main" in
      "$XDG_RUNTIME_DIR"/yk-vault/unpack.*) ;;
      *)
        echo "unexpected default unpack path: $unpacked_main" >&2
        exit 1
        ;;
    esac
    test "$(stat -c '%a' "$unpacked_main")" = "700"
    diff -r --no-dereference "$src_dir" "$unpacked_main"

    # 主系を紛失した想定で、予備鍵のみでも同一内容を展開できること
    unpacked_backup="$TMPDIR/unpacked-backup"
    yk-vault unpack -i "$keys_dir/backup.key" -d "$unpacked_backup" "$archive" >/dev/null
    diff -r --no-dereference "$src_dir" "$unpacked_backup"

    # --- 4. encrypt / decrypt: 単一ファイルおよび PEM アーマー入出力 ---
    single_enc="$TMPDIR/memo.txt.age"
    yk-vault encrypt -o "$single_enc" "$src_dir/memo.txt"
    dec_auto="$(yk-vault decrypt -i "$keys_dir/backup.key" "$single_enc")"
    cmp -s "$src_dir/memo.txt" "$dec_auto"

    armored_enc="$TMPDIR/armored.age"
    printf 'inline-secret-payload\n' | yk-vault encrypt -a -o "$armored_enc" -
    grep -q '^-----BEGIN AGE ENCRYPTED FILE-----$' "$armored_enc"
    test "$(yk-vault decrypt -i "$keys_dir/main.key" -o - "$armored_enc")" = "inline-secret-payload"

    # --- 5. sops: .sops.yaml 無しでの in-place 暗号化（-i 透過）と予備鍵での復号 ---
    sops_file="$TMPDIR/secrets.yaml"
    cat >"$sops_file" <<'EOF'
    api_token: plain-secret-value-123
    nested:
        pin: secret-pin-9876
    EOF
    cp "$sops_file" "$TMPDIR/secrets.orig.yaml"

    # YubiKey 未接続（SOPS_AGE_KEY_CMD 未実行）のまま sops --encrypt -i が動作すること
    yk-vault sops --encrypt -i "$sops_file"
    if grep -q 'plain-secret-value-123' "$sops_file"; then
      echo "plaintext remained in encrypted sops file" >&2
      exit 1
    fi
    grep -q '^api_token: ENC\[' "$sops_file"

    # 予備鍵（--identity）で復号して元の YAML と一致すること
    yk-vault sops --identity "$keys_dir/backup.key" --decrypt "$sops_file" >"$TMPDIR/secrets.dec.yaml"
    diff -u "$TMPDIR/secrets.orig.yaml" "$TMPDIR/secrets.dec.yaml"

    # --- 6. rekey: 主系鍵の失効と新鍵へのローテーション ---
    cat >"$XDG_CONFIG_HOME/yk-vault/recipients" <<EOF
    $pub_backup # backup
    $pub_new    # replacement
    EOF

    yk-vault rekey -i "$keys_dir/backup.key" "$archive" "$single_enc" "$armored_enc" "$sops_file"
    grep -q '^-----BEGIN AGE ENCRYPTED FILE-----$' "$armored_enc"

    # 失効した旧主系鍵ではいずれも復号できないこと
    if yk-vault unpack -i "$keys_dir/main.key" -d "$TMPDIR/should-fail" "$archive" >/dev/null 2>&1; then
      echo "revoked main key unexpectedly decrypted archive" >&2
      exit 1
    fi
    if yk-vault decrypt -i "$keys_dir/main.key" -o - "$single_enc" >/dev/null 2>&1; then
      echo "revoked main key unexpectedly decrypted single file" >&2
      exit 1
    fi
    if yk-vault sops --identity "$keys_dir/main.key" --decrypt "$sops_file" >/dev/null 2>&1; then
      echo "revoked main key unexpectedly decrypted sops file" >&2
      exit 1
    fi

    # 新しく追加した鍵でアーカイブ・単一ファイル・アーマー・SOPS すべて復号できること
    unpacked_new="$TMPDIR/unpacked-new"
    yk-vault unpack -i "$keys_dir/new.key" -d "$unpacked_new" "$archive" >/dev/null
    diff -r --no-dereference "$src_dir" "$unpacked_new"
    yk-vault decrypt -i "$keys_dir/new.key" -o "$TMPDIR/memo.new.txt" "$single_enc"
    cmp -s "$src_dir/memo.txt" "$TMPDIR/memo.new.txt"
    test "$(yk-vault decrypt -i "$keys_dir/new.key" -o - "$armored_enc")" = "inline-secret-payload"
    yk-vault -i "$keys_dir/new.key" sops --decrypt "$sops_file" >"$TMPDIR/secrets.new.yaml"
    diff -u "$TMPDIR/secrets.orig.yaml" "$TMPDIR/secrets.new.yaml"

    touch "$out"
  ''
