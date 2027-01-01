# GCE インスタンスへの導入

`agentbox-x86-64-gce` は Google Compute Engine（GCE）で動くエージェント常駐用ホスト。手元でビルドした
イメージを GCE に取り込んでインスタンスを作る。無料枠の e2-micro（2 vCPU、メモリ 1 GB）を想定する。

- [構成](#構成)
- [無料枠の条件](#無料枠の条件)
- [導入手順](#導入手順)
- [構成の更新](#構成の更新)
- [安全上の前提](#安全上の前提)
- [VM での検証](#vm-での検証)

## 構成

| 項目 | 内容 |
|---|---|
| ディスク | GPT。ESP（systemd-boot）と ext4 のルート。暗号化なし（GCE 既定の保存時暗号化のみ）。ルートは初回起動時にディスク全体へ拡張 |
| 起動 | UEFI（`UEFI_COMPATIBLE`）。Secure Boot なし |
| SSH | `modules/common/ssh-keys.nix` の公開鍵のみ。sshd は常時起動。`user` と `root` に同じ鍵を登録。**`tailscale0` 経由の着信のみ許可** |
| Tailscale | `modules/nixos/tailscale.nix`（外向き NAT traversal / DERP のみ、`openFirewall = false`、`--accept-routes=false`、`--ssh=false`）。初回ログイン URL はシリアルコンソールへ出力 |
| 管理 | `user` はパスワードなしで sudo 不可。管理は `root` で接続して行う |
| ホスト鍵 | 初回起動時に ECDSA P-384 を生成。起動のたびに公開鍵をシリアルコンソールへ出力 |
| GCE の機能 | メタデータによる SSH 鍵配布、OS Login、ゲストエージェント、起動スクリプトは使わない |
| メモリ | zram（`base.nix`）と 2 GiB のスワップファイル（`/var/lib/swapfile`） |
| ファイアウォール | 有効。外部インタフェースの開放ポートはゼロ（`ssh.firewallInterfaces = [ "tailscale0" ]`）。VPC 側も外部からの TCP 22 許可は不要 |

構成要素:

| ファイル | 内容 |
|---|---|
| `hosts/agentbox-x86-64-gce/default.nix` | ホスト名、スワップファイル |
| `modules/nixos/gce.nix` | GCE 向けの起動・ディスク・Tailscale 限定 SSH 設定と取り込み用イメージ（`system.build.gceImage`） |
| `modules/nixos/base.nix`・`modules/nixos/ssh.nix`・`modules/nixos/tailscale.nix` | 他ホストと共通の基本設定・SSH・Tailscale |

## 無料枠の条件

[Google Cloud の無料枠](https://docs.cloud.google.com/free/docs/free-cloud-features#compute)のうち本構成に関わるもの:

- e2-micro 1 台（プリエンプティブルでないもの）。リージョンは `us-west1`、`us-central1`、`us-east1`
- 標準永続ディスク 30 GB（月あたり）
- 北米からの送信 1 GB（月あたり。中国・オーストラリア宛てを除く）

## 導入手順

`<バケット名>`、`<イメージ名>` は任意。ゾーンは無料枠のリージョンから選ぶ。

### 1. イメージを作る

```bash
nix build .#gce-image
# result/agentbox-x86-64-gce.raw.tar.gz
```

作成は QEMU の VM 内で行うため、KVM が使える x86_64 Linux を推奨する。

### 2. Cloud Storage 経由で取り込む

```bash
gcloud storage buckets create gs://<バケット名> --location=us-west1 --uniform-bucket-level-access
gcloud storage cp result/agentbox-x86-64-gce.raw.tar.gz gs://<バケット名>/
gcloud compute images create <イメージ名> \
  --source-uri=gs://<バケット名>/agentbox-x86-64-gce.raw.tar.gz \
  --storage-location=us-west1 \
  --guest-os-features=UEFI_COMPATIBLE
```

取り込み後はバケットを削除してよい。インスタンス作成後はカスタムイメージも削除できる（保管には無料枠外の費用がかかる）。

### 3. インスタンスを作る

```bash
gcloud compute instances create agentbox-x86-64-gce \
  --zone=us-west1-b \
  --machine-type=e2-micro \
  --image=<イメージ名> \
  --boot-disk-type=pd-standard \
  --boot-disk-size=30GB \
  --no-shielded-secure-boot \
  --no-service-account --no-scopes
```

`--no-service-account --no-scopes` で、インスタンス上のエージェントに Google Cloud の認証情報を渡さない。

SSH は `tailscale0` 経由のみで受け付けるため、VPC ファイアウォールで外部からのインバウンド許可（`default-allow-ssh` 等）を開ける必要はない。専用 VPC を使う場合はすべてのインバウンド許可ルールを置かない（外向き通信のみ許可）。

### 4. ホスト鍵を記録し、Tailscale へ参加させる

シリアルコンソールの出力からホスト公開鍵を取り出して `hosts/agentbox-x86-64-gce/ssh_known_hosts` に記録し、併せて出力される Tailscale 認証 URL（`https://login.tailscale.com/a/...`）をブラウザで開いてノードを Tailnet へ登録する。
出力は認証付きの GCP API で読むため、事前認証鍵をメタデータやイメージへ埋め込まず、初回接続のホスト鍵も事前に照合できる。

```bash
# シリアルコンソールからホスト公開鍵を記録する
gcloud compute instances get-serial-port-output agentbox-x86-64-gce --zone=us-west1-b |
  grep -ao 'ssh-host-key: .*' | tail -n1 | tr -d '\r' | cut -d' ' -f2- \
  >hosts/agentbox-x86-64-gce/ssh_known_hosts
grep -q '^agentbox-x86-64-gce ecdsa-sha2-nistp384 ' hosts/agentbox-x86-64-gce/ssh_known_hosts
git add hosts/agentbox-x86-64-gce/ssh_known_hosts

# 初回起動時に出力される Tailscale 認証 URL を確認する
gcloud compute instances get-serial-port-output agentbox-x86-64-gce --zone=us-west1-b |
  grep -Eo 'https://login\.tailscale\.com/a/[A-Za-z0-9]+' | tail -n1
```

起動直後でまだ出力されていなければ少し待って再実行する。Tailscale の認証状態は `/var/lib/tailscale/tailscaled.state` に永続化されるため、2 回目以降の起動では自動で Tailnet へ再接続する。インスタンスを作り直したらホスト鍵と Tailscale 登録をやり直す。

### 5. 接続する

メイン PC 側で `sudo tailscale up` を実行した状態で、Tailscale のアドレス（`tailscale status` で確認した `100.x.y.z` または MagicDNS 名）へ接続する。`~/.ssh/config` に OpenSC の `PKCS11Provider` を設定済みのため、YubiKey を接続してタッチするだけで認証できる。

```bash
ts_address="$(tailscale ip -4 agentbox-x86-64-gce)"
ssh -o StrictHostKeyChecking=yes \
  -o UserKnownHostsFile=hosts/agentbox-x86-64-gce/ssh_known_hosts \
  -o HostKeyAlias=agentbox-x86-64-gce user@"$ts_address"
```

## 構成の更新

メモリが 1 GB のため、評価とビルドはメイン PC で行い、閉包だけを Tailscale 経由で転送する。

```bash
ts_address="$(tailscale ip -4 agentbox-x86-64-gce)"
NIX_SSHOPTS="-o StrictHostKeyChecking=yes -o UserKnownHostsFile=hosts/agentbox-x86-64-gce/ssh_known_hosts -o HostKeyAlias=agentbox-x86-64-gce" \
  nixos-rebuild switch --flake .#agentbox-x86-64-gce --target-host root@"$ts_address"
```

## 安全上の前提

- ディスクは暗号化しない。GCE のプロジェクトでディスクやスナップショットを操作できる者はデータを読める。
  エージェントの認証情報などはこの前提で置く。
- 外部インタフェースは全ポート閉鎖であり、SSH は `tailscale0` 経由の公開鍵認証のみ受け付ける。秘密鍵は YubiKey PIV にのみ置く。エージェントは `user` で動き、root になれない。
- メタデータの SSH 鍵と OS Login を使わないため、コンソールや `gcloud compute ssh` からは接続できない。
  接続できなくなったらインスタンスを作り直す。

## VM での検証

e2-micro と同じ 2 vCPU・1 GiB メモリの QEMU の VM（UEFI、virtio-scsi、virtio-net）でイメージを起動して確かめる。

```bash
nix run .#test-gce-image
```

作業ツリーを `.work/gce-test/src` に複製し、複製側にだけ検証用の公開鍵を加えて次を行う。

1. イメージをビルドし、`disk.raw` を 10 GiB に広げて起動する。
2. シリアル出力のホスト鍵で検証した SSH（`root`・`user`）、`user` が sudo を使えないこと、sshd と
   ファイアウォールの設定、ルートの拡張、スワップ、ゲストエージェントがないことを確かめる。
3. 手元でビルドした構成を `nixos-rebuild switch --target-host` で適用し、再起動後に新しい世代で起動すること、
   ホスト鍵が変わらないことを確かめる。

ログは `.work/gce-test/vm/` に残る。

次は GCE 上でのみ確かめられる。

- GCE の UEFI ファームウェアによる起動と、ディスク・NIC の認識
- `get-serial-port-output` によるシリアル出力の取得
- GCE の DHCP とメタデータサーバによる時刻同期
