# YubiKey による暗号化・復旧（yk-vault / SOPS）

任意の平文・ファイル・ディレクトリ群、および構造化設定ファイル（YAML / JSON / ENV 等）を YubiKey の PIV 機能（`age-plugin-yubikey`）で手動暗号化・復旧する手順をまとめる。

- [設計と境界](#設計と境界)
- [初回セットアップ（主系・予備 YubiKey）](#初回セットアップ主系予備-yubikey)
- [日常の暗号化・復号手順](#日常の暗号化復号手順)
- [新規ホスト導入時・再インストール時の復旧](#新規ホスト導入時再インストール時の復旧)
- [YubiKey 紛失・故障時の復旧と鍵ローテーション](#yubikey-紛失故障時の復旧と鍵ローテーション)

## 設計と境界

- **仕組みとデータの分離**: 本リポジトリは公開前提で扱うため、暗号化・復旧ツール（`yk-vault`）と公開鍵（`modules/common/yubikey-recipients.nix`）のみを置き、暗号化済みデータ本体はリポジトリ外（別ストレージまたはプライベートリポジトリ）で保管する。
- **同一 YubiKey PIV 鍵の共用**: `age-plugin-yubikey` が生成する P-256 PIV スロット鍵 1 組を、`tar` + `zstd` + `age` による一括アーカイブと `sops` による構造化ファイル編集の双方で共用する。`gpg-agent` / `scdaemon` は使用せず、`modules/nixos/base.nix` の `pcscd` のみで動作する。
- **主系・予備のマルチ recipient 冗長化**: PIV 秘密鍵はハードウェア外へエクスポートできないため、主系 YubiKey と予備 YubiKey の双方の公開鍵（`age1yubikey1...`）を recipient に並べて暗号化する。
  - **暗号化時**: 公開鍵のみを参照するため、YubiKey を接続せずに実行できる。
  - **復号・復旧時**: `age-plugin-yubikey --identity` で接続中の YubiKey から identity stub を動的取得するため、ホスト側に鍵設定ファイルを事前配置しなくても、主系・予備のいずれか 1 本を接続して PIN 入力と物理タッチを行えば復号できる。
- **永続ディスクへの平文残留防止**: `yk-vault unpack`（`-d` 省略時）および `yk-vault decrypt`（`-o` 省略時）は `$XDG_RUNTIME_DIR/yk-vault/`（RAM 上の tmpfs、権限 `0700`）へ展開・出力し、SSD 上に平文を残さない。

| 用途 | サブコマンド | 形式・特徴 |
|---|---|---|
| 複数ファイル・ディレクトリ群の一括保管 | `yk-vault pack` / `unpack` | `.tar.zst.age`。ファイル名・階層構造を含めて秘匿し、平文の一時ファイルを作らずストリーム処理する |
| 単一ファイル・標準入出力の暗号化 | `yk-vault encrypt` / `decrypt` | `.age`（`-a` で PEM アーマーテキスト出力にも対応） |
| 構造化設定ファイルの編集・差分管理 | `yk-vault sops` | YAML / JSON / ENV / INI の値のみを暗号化し、`sops` によるインプレース編集とキー単位の `git diff` に対応する |
| 鍵交換後の再暗号化 | `yk-vault rekey` | `.age`（ストリーム再暗号化）と SOPS ファイル（`sops updatekeys`）の双方を新しい recipient 集合へ更新する |

## 初回セットアップ（主系・予備 YubiKey）

主系 YubiKey と予備 YubiKey を **1 本ずつ** 接続して同じ手順を実施する。

### 1. スマートカードデーモンと YubiKey の認識を確認する

`modules/nixos/base.nix` 適用済みホストでは `pcscd` が既定で有効になっている。未適用環境や Live ISO では先に `sudo systemctl start pcscd` を実行する。

```bash
ykman piv info
```

### 2. PIV の PIN・PUK・Management Key を初期値から変更する

PIV を未初期化の YubiKey では、工場出荷時の既定値（初期 PIN `123456`、初期 PUK `12345678`、既定 Management Key）から必ず変更する。既に別用途で PIV PIN 等を設定済みの場合は手順 3 へ進む。

```bash
# PIN を変更する（6〜8 文字、初期値は 123456）
ykman piv access change-pin

# PUK を変更する（6〜8 文字、初期値は 12345678）
ykman piv access change-puk

# ランダムな Management Key を生成し、YubiKey 内の PIN 保護領域へ格納する
# （既定 Management Key の入力を求められた場合は Enter のみでよい）
ykman piv access change-management-key --generate --protect
```

### 3. `age` 用の PIV スロット鍵を生成する

復号のたびに物理タッチを必須とするため `--touch-policy always` を、セッション内の PIN 入力を初回のみとするため `--pin-policy once` を指定する。

```bash
# 主系 YubiKey を接続して実行する
age-plugin-yubikey --generate --pin-policy once --touch-policy always --name yubikey-main

# 主系を抜き、予備 YubiKey を接続して実行する
age-plugin-yubikey --generate --pin-policy once --touch-policy always --name yubikey-backup
```

それぞれ出力される公開鍵（`age1yubikey1...` で始まる行）を控える。後から公開鍵を再確認する場合は、対象の YubiKey を接続して以下を実行する。

```bash
age-plugin-yubikey --list
```

### 4. recipient（公開鍵）を登録する

以下のいずれかの方法で主系・予備の 2 本の公開鍵を登録する。

- **リポジトリで宣言管理する場合（既定）**: `modules/common/yubikey-recipients.nix` のリストへ 2 本の `age1yubikey1...` を記載し、構成を適用する。新規ホスト導入直後に `nix run .#yk-vault` を実行した場合でも同じ recipient 一覧がそのまま使われる。
- **リポジトリ外で保持する場合**: 公開鍵には YubiKey シリアル番号由来の情報が含まれるため、リポジトリへ記載したくない場合は `modules/common/yubikey-recipients.nix` を空リストのままにし、`~/.config/yk-vault/recipients` へ 1 行 1 鍵で記載する（または実行時に `-R <file>` / `YK_VAULT_RECIPIENTS_FILE` を指定する）。

登録後、有効な recipient 一覧を確認する。

```bash
yk-vault recipients
```

## 日常の暗号化・復号手順

### 複数ファイル・ディレクトリ群の一括暗号化と展開（`pack` / `unpack`）

```bash
# ディレクトリや複数ファイルをまとめて暗号化する（YubiKey 未接続で実行可）
yk-vault pack -C ~/secret-src -o /archive/backup.tar.zst.age ssh-keys notes certs

# 接続中の YubiKey（主系または予備）で tmpfs（$XDG_RUNTIME_DIR/yk-vault/unpack.XXXXXX）へ展開する
work="$(yk-vault unpack /archive/backup.tar.zst.age)"
ls -la "$work"

# 参照・コピー後は tmpfs 上の平文を削除する
rm -rf "$work"

# 展開先ディレクトリを明示指定する場合（暗号化済み LUKS ボリューム上など）
yk-vault unpack -d ~/restored /archive/backup.tar.zst.age
```

### 単一ファイル・標準入出力の暗号化と復号（`encrypt` / `decrypt`）

```bash
# 単一ファイルを暗号化する（-o 省略時は <file>.age）
yk-vault encrypt memo.txt

# テキスト貼り付け向けに PEM アーマー形式で標準入力から暗号化する
printf 'recovery-passphrase\n' | yk-vault encrypt -a -o note.age -

# tmpfs 上の一時ファイルへ復号し、出力パスを受け取る
plain="$(yk-vault decrypt memo.txt.age)"
cat "$plain"
rm -f "$plain"

# 標準出力へ直接復号する
yk-vault decrypt -o - note.age
```

### SOPS による構造化ファイルの暗号化・編集・復号（`sops`）

カレントディレクトリから上位に `.sops.yaml` が無い場合は、登録済み recipient（`SOPS_AGE_RECIPIENTS`）が自動適用される。`.sops.yaml` が存在するプロジェクト内では `.sops.yaml` のルールが優先される。

```bash
# 新規作成または既存 SOPS ファイルを $EDITOR（vim）で編集し、保存時に暗号化する
yk-vault sops secrets.yaml

# 既存の平文 YAML / JSON / ENV をインプレース暗号化する（YubiKey 未接続で実行可）
yk-vault sops --encrypt -i secrets.yaml

# 標準出力へ復号する（YubiKey の PIN + タッチが必要）
yk-vault sops --decrypt secrets.yaml
```

## 新規ホスト導入時・再インストール時の復旧

新規ホストの初期導入直後（Home Manager 未適用）でも、本リポジトリを取得すれば `nix run .#yk-vault`（または `nix develop .#bootstrap` 内での `yk-vault`）で即座に復旧できる。

```bash
# pcscd が未起動の環境（Live ISO 等）のみ先に起動する
sudo systemctl start pcscd

# 主系または予備 YubiKey を接続してアーカイブを tmpfs へ展開する
nix --extra-experimental-features 'nix-command flakes' run .#yk-vault -- \
  unpack /path/to/backup.tar.zst.age
```

## YubiKey 紛失・故障時の復旧と鍵ローテーション

片方の YubiKey を紛失・故障した場合は、残っているもう 1 本の YubiKey で既存データを復号しつつ、新しい予備 YubiKey を加えて再暗号化する（紛失した旧鍵での復号を不能にする）。

1. 新しく用意した交換用 YubiKey に対し、[初回セットアップ](#初回セットアップ主系予備-yubikey)の手順 1〜3 を実施して新しい公開鍵（`age1yubikey1...`）を発行する。
2. `modules/common/yubikey-recipients.nix`（または `~/.config/yk-vault/recipients`）を更新し、**紛失・故障した YubiKey の公開鍵を削除して新しい公開鍵へ差し替える**。
   - `nixos-rebuild` 適用前に即座に再暗号化したい場合は、更新後の公開鍵 2 行を書いた一時ファイルを `-R new-recipients.txt` で指定してもよい。
3. **手元に残っている有効な YubiKey** を接続し、保管している暗号化ファイル群へ `yk-vault rekey` を実行する。

```bash
# .age アーカイブ・単一 .age ファイル・SOPS ファイルをまとめて新しい recipient 集合へ再暗号化する
yk-vault rekey /archive/backup.tar.zst.age /archive/secrets.yaml
```

- `.age` ファイルは平文をディスクへ書き出さず、メモリ上のパイプで復号・再暗号化してアトミックに置換される。
- SOPS ファイルは `sops updatekeys` によりデータ暗号化鍵（DEK）のラップ先のみが更新される。

4. 残存していた YubiKey を抜き、**新しく追加した YubiKey 単体** を接続して復号できることを確認する。

```bash
work="$(yk-vault unpack /archive/backup.tar.zst.age)"
rm -rf "$work"
yk-vault sops --decrypt /archive/secrets.yaml >/dev/null
```
