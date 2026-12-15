# GCE インスタンスへの導入

`agentbox-x86-64-gce` は、Google Compute Engine（GCE）の VM で動くエージェント常駐用のホストである。
手元でビルドしたディスクイメージを GCE に取り込み、そのイメージからインスタンスを作る。
Google Cloud の無料枠の e2-micro（2 vCPU、メモリ 1 GB）で動かすことを想定する。

- [構成](#構成)
- [無料枠の条件](#無料枠の条件)
- [導入手順](#導入手順)
- [構成の更新](#構成の更新)
- [安全上の前提](#安全上の前提)
- [VM での検証](#vm-での検証)

## 構成

| 項目 | 内容 |
|---|---|
| ディスク | GPT。ESP（systemd-boot）と ext4 のルート。暗号化しない（GCE の既定の保存時暗号化のみ）。ルートは初回起動時にディスク全体へ拡張する |
| 起動 | UEFI。イメージに `UEFI_COMPATIBLE` を付けて取り込む。Secure Boot は使わない |
| SSH | `modules/common/ssh-keys.nix` の公開鍵による認証のみ。sshd は常時起動する。`user` と `root` に同じ公開鍵を登録する |
| 管理用ユーザ | `user` にはパスワードを設定せず、sudo は使えない。構成の更新などの管理は `root` で接続して行う |
| ホスト鍵 | 初回起動時に ed25519 の鍵を生成する。起動のたびに公開鍵を known_hosts の行の形でシリアルコンソールへ出力する |
| GCE の機能 | メタデータによる SSH 鍵の配布、OS Login、ゲストエージェント、起動スクリプトは使わない |
| メモリ | zram（`base.nix`）と 2 GiB のスワップファイル（`/var/lib/swapfile`） |
| ファイアウォール | 有効。TCP 22 は sshd の稼働中のみ開く（`ssh.nix`）。GCE の VPC ファイアウォールでも TCP 22 を許可する |

構成要素:

| ファイル | 内容 |
|---|---|
| `hosts/agentbox-x86-64-gce/default.nix` | ホスト名、スワップファイル |
| `modules/nixos/gce.nix` | GCE 向けの起動・ディスク・SSH の設定と、取り込み用イメージ（`system.build.gceImage`） |
| `modules/nixos/base.nix`・`modules/nixos/ssh.nix` | 他のホストと共通の基本設定と SSH |

## 無料枠の条件

[Google Cloud の無料枠](https://docs.cloud.google.com/free/docs/free-cloud-features#compute)のうち、
本構成に関わるものは次のとおりである。

- e2-micro のインスタンス 1 台（プリエンプティブルでないもの）。リージョンは `us-west1`、`us-central1`、`us-east1` のいずれか
- 標準永続ディスク 30 GB（月あたり）
- 北米から各地域への送信データ 1 GB（月あたり。中国とオーストラリア宛てを除く）

## 導入手順

以下の `<バケット名>`、`<イメージ名>` は任意の名前に置き換える。ゾーンは無料枠の対象リージョン内から選ぶ。

### 1. イメージを作る

```bash
nix build .#gce-image
# result/agentbox-x86-64-gce.raw.tar.gz
```

イメージの作成は QEMU の VM の中で行うため、x86_64 の Linux で KVM が使える環境を推奨する。

### 2. Cloud Storage へ置き、GCE に取り込む

```bash
gcloud storage buckets create gs://<バケット名> --location=us-west1 --uniform-bucket-level-access
gcloud storage cp result/agentbox-x86-64-gce.raw.tar.gz gs://<バケット名>/
gcloud compute images create <イメージ名> \
  --source-uri=gs://<バケット名>/agentbox-x86-64-gce.raw.tar.gz \
  --guest-os-features=UEFI_COMPATIBLE
```

取り込み後は Cloud Storage のオブジェクトとバケットを削除してよい。

### 3. インスタンスを作る

```bash
gcloud compute instances create agentbox-x86-64-gce \
  --zone=us-west1-b \
  --machine-type=e2-micro \
  --image=<イメージ名> \
  --boot-disk-type=pd-standard \
  --boot-disk-size=30GB \
  --no-service-account --no-scopes
```

`--no-service-account --no-scopes` により、インスタンス内からメタデータサーバ経由で Google Cloud の
認証情報を取得できないようにする。インスタンス上のエージェントに Google Cloud の操作権限を与えない。

デフォルトの VPC は TCP 22 を全アドレスから許可する（`default-allow-ssh`）。接続元を限定する場合は
この規則の送信元を変更する。

```bash
gcloud compute firewall-rules update default-allow-ssh --source-ranges=<接続元のアドレス>/32
```

### 4. ホスト鍵を記録する

シリアルコンソールの出力からホスト公開鍵を取り出し、`hosts/agentbox-x86-64-gce/ssh_known_hosts` に
記録する。シリアルコンソールの出力は Google Cloud の認証を経た API で読むため、初回の SSH 接続で
鍵を受け入れるのではなく、この鍵で接続先を検証する。

```bash
gcloud compute instances get-serial-port-output agentbox-x86-64-gce --zone=us-west1-b |
  grep -ao 'ssh-host-key: .*' | tail -n1 | tr -d '\r' | cut -d' ' -f2- \
  >hosts/agentbox-x86-64-gce/ssh_known_hosts
git add hosts/agentbox-x86-64-gce/ssh_known_hosts
```

インスタンスを作り直した場合はホスト鍵が変わるため、記録し直す。

### 5. 接続する

```bash
address="$(gcloud compute instances describe agentbox-x86-64-gce --zone=us-west1-b \
  --format='get(networkInterfaces[0].accessConfigs[0].natIP)')"
ssh -o UserKnownHostsFile=hosts/agentbox-x86-64-gce/ssh_known_hosts \
  -o HostKeyAlias=agentbox-x86-64-gce user@"$address"
```

## 構成の更新

メモリが 1 GB のため、構成の評価とビルドはメイン PC で行い、閉包だけをインスタンスへ転送する。

```bash
NIX_SSHOPTS="-o UserKnownHostsFile=hosts/agentbox-x86-64-gce/ssh_known_hosts -o HostKeyAlias=agentbox-x86-64-gce" \
  nixos-rebuild switch --flake .#agentbox-x86-64-gce --target-host root@"$address"
```

## 安全上の前提

- ディスクは暗号化しない。GCE のプロジェクトでディスクやスナップショットを操作できる者は、
  インスタンスのデータを読める。秘密情報（エージェントの認証情報など）はこの前提で置く。
- `root` は公開鍵でのみ接続できる。公開鍵に対応する秘密鍵はメイン PC にのみ置き、
  インスタンスには置かない。インスタンス上で動くエージェントは `user` の権限で動き、
  root にはなれない。
- メタデータによる SSH 鍵の配布と OS Login を使わないため、Google Cloud のコンソールや
  `gcloud compute ssh` からは接続できない。接続できなくなった場合はインスタンスを作り直す。

## VM での検証

イメージを、e2-micro と同じ 2 vCPU・1 GiB メモリの QEMU の VM（UEFI、virtio-scsi のディスク、
virtio-net の NIC）で起動して確かめる。

```bash
nix run .#test-gce-image
```

作業ツリーを `.work/gce-test/src` に複製し、複製側にのみ検証用の公開鍵を加えてイメージをビルドする。
取り出した `disk.raw` を 10 GiB に広げて起動し、シリアルコンソールに出力されたホスト公開鍵で検証した
SSH 接続（`root` と `user`）、`user` が sudo を使えないこと、sshd とファイアウォールの設定、
ルートの拡張、スワップ、GCE のゲストエージェントを含まないことを確かめる。続けて、手元でビルドした
構成を `nixos-rebuild switch --target-host` で適用し、再起動後に新しい世代で起動すること、
ホスト鍵が変わらないことを確かめる。VM のログは `.work/gce-test/vm/` に残る。

次の項目は VM で再現できないため、GCE 上でのみ確かめられる。

- GCE の UEFI ファームウェアによる起動と、GCE が接続する仮想デバイス（ディスク・NIC）の認識
- シリアルコンソールの出力の取得（`get-serial-port-output`）
- GCE の DHCP とメタデータサーバによる時刻同期
