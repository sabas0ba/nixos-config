# 画面を接続しない機器へのリモート導入

画面・キーボードを接続しない小型機（エージェント常駐用の `agentbox-x86-64-pc`、`agentbox-aarch64-rpi5`）へ、
メイン PC から LAN 越しに NixOS を導入する手順である。x86_64 の小型 PC と Raspberry Pi 5 を
同じ手順で扱う。

- [対象ホストと構成](#対象ホストと構成)
- [導入手順](#導入手順)
- [機種による違い](#機種による違い)
- [起動時の LUKS 解除](#起動時の-luks-解除)
- [安全上の前提](#安全上の前提)
- [VM での検証](#vm-での検証)
- [新しいホストの追加](#新しいホストの追加)

## 対象ホストと構成

ホスト名は `agentbox-<アーキテクチャ>-<機種>` とする。アーキテクチャは nixpkgs の system 名に合わせ、
ホスト名に使えない下線は `-` に置き換える（`x86-64`、`aarch64`）。機種は汎用の UEFI 機を `pc`、
Raspberry Pi 5 を `rpi5`、Google Compute Engine の VM を `gce` とする。
GCE の VM（`agentbox-x86-64-gce`）は本書の手順ではなく、イメージで導入する（[gce.md](gce.md)）。

| ホスト | 機種 | 起動方式 | LUKS の解除 |
|---|---|---|---|
| `agentbox-x86-64-pc` | x86_64 の小型 PC（Intel N100 機など、TPM2 搭載） | UEFI + Secure Boot（Lanzaboote） | TPM2 で自動解除。失敗時は initrd の SSH から入力 |
| `agentbox-aarch64-rpi5` | Raspberry Pi 5（NVMe） | ファームウェアが FIRMWARE パーティションのカーネルを直接起動（nixos-raspberrypi） | 起動のたびに initrd の SSH から入力 |

共通の構成要素:

| ファイル | 内容 |
|---|---|
| `modules/disko/luks-btrfs.nix` | ディスクを起動パーティション（vfat）と LUKS（btrfs: `/`・`/home`・`/nix`）に分割する disko の定義 |
| `modules/nixos/remote-host.nix` | 起動時から sshd を待ち受ける。initrd でネットワークと SSH（既定ポート 2222）を起動する |
| `modules/nixos/firmware-boot-partition.nix` | 起動パーティションを Raspberry Pi のファームウェアが読む FIRMWARE パーティション（`/boot/firmware`）とする。`agentbox-aarch64-rpi5` と検証用の `agentbox-aarch64-vm` が用いる |
| `modules/nixos/installer.nix` | 導入用起動媒体（ISO / SD カードイメージ）。sshd を公開鍵認証のみで待ち受ける |
| `modules/common/ssh-keys.nix` | 管理用ユーザ・起動媒体の root・initrd の root に登録する公開鍵 |
| `pkgs/provision/` | `nix run .#provision`（導入）と `nix run .#unlock`（起動時の LUKS 解除） |

導入先ディスクは既定で `/dev/nvme0n1` である。異なる場合は `hosts/<host>/default.nix` で
`agentDisk.device` を設定する。

## 導入手順

いずれもメイン PC の nixos-config 作業ツリーで行う。

### 1. 導入用起動媒体を作る

```bash
# x86_64 の小型 PC 向け（ISO）
nix build .#installer-iso
ls result/iso/

# Raspberry Pi 5 向け（SD カードイメージ）。aarch64 のビルド環境が必要（機種による違いを参照）
nix build .#packages.aarch64-linux.installer-rpi5
ls result/sd-image/
```

生成物を USB メモリ（ISO）または microSD カード（SD カードイメージ、`.img.zst` は展開してから）に
書き込む。書き込み先のデバイス名は `lsblk` で確認し、誤ったディスクに書き込まないようにする。

### 2. 機器を準備する

1. 機器を有線 LAN に接続する。
2. x86_64 機のみ: ファームウェア設定で Secure Boot の鍵を消去し、Setup Mode にする
   （メニュー名は機種により「Reset to Setup Mode」「Clear Secure Boot keys」など）。
   Setup Mode にできない場合は手順 3 で `--no-enroll` を付け、導入後に
   [setup.md](setup.md#secure-boot-と-tpm2-自動解除) の手順で鍵を登録する。
3. 起動媒体から起動する。起動後は DHCP で割り当てられたアドレス、または
   `nixos-installer.local`（mDNS）で到達できる。

`provision` には IP アドレスを渡す。導入後の再起動で機器のホスト名が変わり、initrd は mDNS で
名前を公開しないためである。ルータで機器の MAC アドレスに固定のアドレスを割り当てておくと、
起動媒体・initrd・導入後のシステムで同じアドレスになる。再起動後に別のアドレスが割り当てられて
接続できない場合、`provision` は新しいアドレスの入力を求める。

### 3. 導入する

```bash
nix run .#provision -- <host> <address>
# 例: nix run .#provision -- agentbox-x86-64-pc 192.168.1.50
```

`provision` は次を順に行う。対話入力は最初の 3 項目だけである。

1. 接続先が導入用起動媒体であること、アーキテクチャ、導入先ディスク、（x86_64 では）Setup Mode を確かめる。
2. ディスク消去の確認としてホスト名の入力を求める。
3. LUKS のパスフレーズと管理用ユーザ `user` のパスワード（sudo に使用）の入力を求める。
4. nixos-anywhere でディスクを初期化し、`hosts/<host>/hardware-configuration.nix` を生成する。
5. 導入後の sshd と initrd の SSH のホスト鍵を導入先で生成し、公開鍵を
   `hosts/<host>/ssh_known_hosts` に記録する。
6. x86_64 では Secure Boot の署名鍵を導入先で生成する（`/var/lib/sbctl`）。
7. NixOS を導入し、`user` のパスワードを設定する。
8. x86_64 では Secure Boot の鍵をファームウェアに登録する。
9. 電源を切る。

電源が切れたら起動媒体を取り外し、機器の電源を入れる。`provision` は待機を続け、次を行う。

10. initrd の SSH に接続し、LUKS を解除する。
11. 起動後の SSH に接続する。
12. x86_64 では Secure Boot が有効であることを確かめ、回復キーと TPM2（PCR 7）の鍵を LUKS に登録する。
    回復キーは画面に一度だけ表示されるため、紙などに控えて機器と別に保管する。

Secure Boot が有効になっていない場合（ファームウェアが鍵登録後に自動で有効化しない機種）は、
手順 12 の前で終了する。ファームウェア設定で Secure Boot を有効にして起動し、
`nix run .#unlock -- <host> <address>` で解除してから、次で残りを行う。

```bash
nix run .#provision -- --resume <host> <address>
```

### 4. 生成物をコミットする

`provision` は次の 2 ファイルを作業ツリーに生成し、`git add --intent-to-add` で flake から
参照できる状態にする。内容を確認してコミットする。

- `hosts/<host>/hardware-configuration.nix`（生成物。手で編集しない）
- `hosts/<host>/ssh_known_hosts`（導入後の sshd と initrd のホスト公開鍵）

以降の構成変更は、導入済みホストへ `nixos-rebuild switch --target-host` 等で適用する。

## 機種による違い

| 項目 | `agentbox-x86-64-pc`（x86_64） | `agentbox-aarch64-rpi5`（Raspberry Pi 5） |
|---|---|---|
| 起動媒体 | `nix build .#installer-iso`（メイン PC でビルド可能） | `nix build .#packages.aarch64-linux.installer-rpi5`（aarch64 のビルド環境が必要） |
| システムのビルド場所 | メイン PC（`--build-on auto` の判定） | aarch64 をビルドできない場合は導入先（起動媒体上）でビルドする |
| Secure Boot | 導入時に鍵を生成・登録する | 対象外（UEFI Secure Boot を持たない） |
| LUKS の解除 | TPM2 で自動解除 | 起動のたびに `nix run .#unlock` |
| initrd の NIC ドライバ | `r8169`・`igc`・`igb`・`e1000e`・`virtio_net` | `macb` |

Raspberry Pi 5 向けのカーネルとファームウェアは nixos-raspberrypi から取得する。nixpkgs は本
リポジトリの rev に揃え、配布元のバイナリキャッシュは信頼しない（`trustCaches = false`）。
そのため Raspberry Pi 向けカーネルはバイナリキャッシュから取得できず、ソースからビルドする。

- 起動媒体: メイン PC で aarch64 をビルドするには、メイン PC の構成で
  `boot.binfmt.emulatedSystems = [ "aarch64-linux" ];` を有効にする（エミュレーションのため
  カーネルのビルドに数時間かかる）か、aarch64 のリモートビルダを用意する。
- 導入先のシステム: `--build-on auto` は、メイン PC で aarch64 をビルドできない場合に
  導入先（Raspberry Pi 5 上の起動媒体）でビルドする。カーネルのビルドに 1 時間以上かかる。

Raspberry Pi 5 の EEPROM の起動順序が NVMe を含まない場合は、Raspberry Pi OS 等で
`rpi-eeprom-config` により `BOOT_ORDER` に NVMe（`6`）を加える。

## 起動時の LUKS 解除

TPM2 を持たない `agentbox-aarch64-rpi5`、または TPM2 による自動解除に失敗した `agentbox-x86-64-pc` は、
起動途中（initrd）でパスフレーズの入力を待つ。メイン PC から次で入力する。

```bash
nix run .#unlock -- <host> <address>
```

initrd の SSH は `remoteHost.initrdSshPort`（既定 2222）で待ち受け、`modules/common/ssh-keys.nix`
の鍵で root として接続する。接続先のホスト鍵は `hosts/<host>/ssh_known_hosts` で検証する。

TPM2 の鍵が使えなくなった場合（ファームウェア更新、Secure Boot 鍵の変更など）の再登録は
[setup.md](setup.md#secure-boot-と-tpm2-自動解除) の復旧手順に従う。LUKS デバイスは
`/dev/disk/by-partlabel/disk-main-luks` である。

## 安全上の前提

- 起動媒体のホスト鍵は起動ごとに生成されるため、`provision` は初回接続時の鍵を記録し、
  以降の接続をその鍵で検証する（初回接続時の信頼）。導入作業は信頼できる LAN で行う。
- LUKS のパスフレーズと `user` のパスワードは `provision` 自身の SSH 接続（上記の鍵で検証）で
  標準入力として渡し、コマンドライン引数・ファイル・Nix store に置かない。nixos-anywhere の
  SSH 接続はホスト鍵を検証しないため、秘密情報を含まないディスク初期化スクリプトと
  システムの閉包の転送にのみ使う。
- 導入後の sshd と initrd の SSH のホスト鍵は導入先で生成し、秘密鍵は導入先から出さない。
  公開鍵は `hosts/<host>/ssh_known_hosts` に記録し、接続時に `HostKeyAlias` で検証する。
- initrd の SSH ホスト鍵は Nix store と initrd イメージに含めず、暗号化されない起動パーティション
  （ESP / FIRMWARE）に置く。機器を物理的に入手できる者はこの鍵を読めるため、その場合は
  initrd の SSH を装った接続先にパスフレーズを入力させられうる。機器が第三者の手に渡った
  後は `nix run .#unlock` を使わず、機器を回収して確認する。
- Secure Boot の署名鍵（`/var/lib/sbctl`）は導入先で生成し、LUKS 内に置く。
- `provision` は接続先の `/etc/os-release` の `VARIANT_ID` が `installer` でない場合は中止し、
  稼働中のシステムのディスクを初期化しない。

## VM での検証

`agentbox-x86-64-pc` の導入を、Secure Boot（Setup Mode）と TPM2 を備えた QEMU の VM で通しで確かめる。

```bash
nix run .#test-provision
```

作業ツリーを `.work/provision-test/src` に複製し、複製側にのみ検証用の公開鍵を加えて、
起動媒体のビルド、`provision` による導入、媒体を外した起動、初回解除と TPM2 への鍵登録、
導入結果の確認（Secure Boot が有効、LUKS の鍵スロットに TPM2 と回復キー、`sbctl verify` で
systemd-boot と UKI が署名済み）、再起動後の TPM2 による自動解除を行う。最後に TPM2 を外して
起動し、`nix run .#unlock` で initrd の SSH から解除できることを確かめる。これは
Raspberry Pi 5 が起動のたびに使う経路と同じである。KVM が使えない環境では TCG で動くため、
1 時間程度かかる。VM のログは `.work/provision-test/vm/` に残る。

`agentbox-aarch64-rpi5` の導入は、Raspberry Pi 5 固有の部分を除いて aarch64 の VM で通しで確かめる。

```bash
nix run .#test-provision -- agentbox-aarch64-vm
```

`hosts/agentbox-aarch64-vm` は検証専用の構成で、実機には導入しない。`agentbox-aarch64-rpi5` と同じ
モジュール（ディスク構成、`firmware-boot-partition.nix` による FIRMWARE 起動パーティション、
initrd の SSH による解除、管理用の SSH）を使い、カーネルと起動方式だけを QEMU の aarch64 汎用 VM
（`virt` マシン、UEFI、TPM2 なし）向けに置き換える。systemd-boot は `/boot/firmware` に置く。
aarch64 の起動媒体（`packages.aarch64-linux.installer-iso`）で起動した VM に `provision` で導入し、
initrd の SSH による初回解除、導入結果の確認（aarch64 で起動、`/boot/firmware` が vfat、
initrd の SSH ホスト鍵の配置、ルートが LUKS 上、鍵スロットにパスフレーズのみ）、再起動後の
`nix run .#unlock` による解除を行う。

実行には aarch64 のビルド環境が必要である（x86_64 の NixOS では
`boot.binfmt.emulatedSystems = [ "aarch64-linux" ];`）。カーネルは公式のバイナリキャッシュから
取得し、構成固有の小さな生成物だけをエミュレーションでビルドする。VM は TCG で動くため、
`agentbox-x86-64-pc` より時間がかかる。

次の Raspberry Pi 5 固有の部分は VM で再現できないため、実機でのみ確かめられる。

- EEPROM のブートローダから FIRMWARE パーティションの `config.txt` を読み、カーネルを起動する経路
  （nixos-raspberrypi の `raspberry-pi.bootloader = "kernel"`）
- Raspberry Pi 向けカーネル（`linux_rpi-bcm2712`）と、PCIe 接続の NVMe からの起動
- RP1 経由の内蔵有線 NIC（`macb`）による initrd のネットワーク

## 新しいホストの追加

1. `hosts/agentbox-x86-64-pc/default.nix`（x86_64）または `hosts/agentbox-aarch64-rpi5/default.nix`（Raspberry Pi 5）を
   複製し、`networking.hostName` と必要に応じて `agentDisk.device` を変更する。ホスト名は
   [対象ホストと構成](#対象ホストと構成)の規則に従う。
2. `hardware-configuration.nix` は複製元の仮の内容のまま置く（`provision` が置き換える）。
   `ssh_known_hosts` は複製しない。
3. `flake.nix` の `nixosConfigurations` に `<host> = mkAgentHost "<host>";`
   または `<host> = mkPiHost "<host>";` を追加する。
4. 上記の導入手順に従う。
