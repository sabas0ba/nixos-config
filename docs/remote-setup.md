# 画面を接続しない機器へのリモート導入

画面・キーボードのない小型機（`agentbox-x86-64-pc`、`agentbox-aarch64-rpi5`）へ、メイン PC から
LAN 越しに NixOS を導入する。x86_64 の小型 PC と Raspberry Pi 5 は同じ手順で扱う。

- [対象ホストと構成](#対象ホストと構成)
- [導入手順](#導入手順)
- [機種による違い](#機種による違い)
- [起動時の LUKS 解除](#起動時の-luks-解除)
- [安全上の前提](#安全上の前提)
- [VM での検証](#vm-での検証)
- [新しいホストの追加](#新しいホストの追加)

## 対象ホストと構成

ホスト名は `agentbox-<アーキテクチャ>-<機種>`。アーキテクチャは nixpkgs の system 名で、`_` は `-` にする
（`x86-64`、`aarch64`）。機種は汎用 UEFI 機が `pc`、Raspberry Pi 5 が `rpi5`、GCE の VM が `gce`。
GCE の VM（`agentbox-x86-64-gce`）はイメージで導入する（[gce.md](gce.md)）。

| ホスト | 機種 | 起動方式 | LUKS の解除 |
|---|---|---|---|
| `agentbox-x86-64-pc` | x86_64 の小型 PC（N100 機など、TPM2 搭載） | UEFI + Secure Boot（Lanzaboote） | TPM2 で自動。失敗時は initrd の SSH |
| `agentbox-aarch64-rpi5` | Raspberry Pi 5（NVMe） | ファームウェアが FIRMWARE パーティションのカーネルを直接起動（nixos-raspberrypi） | 起動ごとに initrd の SSH |

共通の構成要素:

| ファイル | 内容 |
|---|---|
| `modules/disko/luks-btrfs.nix` | 起動パーティション（vfat）と LUKS（btrfs: `/`・`/home`・`/nix`）のディスク構成 |
| `modules/nixos/remote-host.nix` | 起動時から sshd を待ち受け、initrd で SSH（既定ポート 2222）を起動する |
| `modules/nixos/firmware-boot-partition.nix` | 起動パーティションを FIRMWARE（`/boot/firmware`）にする。`agentbox-aarch64-rpi5` と検証用の `agentbox-aarch64-vm` が使う |
| `modules/nixos/installer.nix` | 導入用起動媒体（ISO / SD カードイメージ）。sshd は公開鍵認証のみ |
| `modules/common/ssh-keys.nix` | 管理用ユーザ・起動媒体の root・initrd の root に登録する公開鍵 |
| `pkgs/provision/` | `nix run .#provision`（導入）と `nix run .#unlock`（起動時の LUKS 解除） |

導入先ディスクの既定は `/dev/nvme0n1`。異なる場合は `hosts/<host>/default.nix` で `agentDisk.device` を設定する。

## 導入手順

メイン PC の nixos-config 作業ツリーで行う。

### 1. 導入用起動媒体を作る

```bash
# x86_64 の小型 PC 向け（ISO）
nix build .#installer-iso
ls result/iso/

# Raspberry Pi 5 向け（SD カードイメージ）。aarch64 のビルド環境が必要
nix build .#packages.aarch64-linux.installer-rpi5
ls result/sd-image/
```

ISO は USB メモリ、SD カードイメージは展開して microSD カードに書き込む。書き込み先は `lsblk` で確かめる。

### 2. 機器を準備する

1. 有線 LAN に接続する。
2. x86_64 機のみ: ファームウェア設定で Secure Boot の鍵を消去し、Setup Mode にする。
   できない場合は手順 3 で `--no-enroll` を付け、導入後に
   [setup.md](setup.md#secure-boot-と-tpm2-自動解除) の手順で鍵を登録する。
3. 起動媒体から起動する。DHCP のアドレスか `nixos-installer.local`（mDNS）で到達できる。

`provision` には IP アドレスを渡す（initrd は mDNS で名前を公開しない）。ルータで MAC アドレスに
固定アドレスを割り当てると、起動媒体・initrd・導入後で同じアドレスになる。再起動後に接続できない場合、
`provision` は新しいアドレスを尋ねる。

### 3. 導入する

```bash
nix run .#provision -- <host> <address>
# 例: nix run .#provision -- agentbox-x86-64-pc 192.168.1.50
```

`provision` の処理（対話入力は 1〜3 のみ）:

1. 接続先が起動媒体であること、アーキテクチャ、導入先ディスク、（x86_64 では）Setup Mode を確かめる。
2. ディスク消去の確認としてホスト名を入力させる。
3. LUKS のパスフレーズと `user` のパスワード（sudo 用）を入力させる。
4. nixos-anywhere でディスクを初期化し、`hosts/<host>/hardware-configuration.nix` を生成する（ホスト鍵を固定した接続で取得する）。
5. sshd と initrd の SSH のホスト鍵を導入先で生成し、公開鍵を `hosts/<host>/ssh_known_hosts` に記録する。
6. x86_64 では Secure Boot の署名鍵を導入先で生成する（`/var/lib/sbctl`）。
7. NixOS を導入し、`user` のパスワードを設定する。
8. x86_64 では Secure Boot の鍵をファームウェアに登録する。
9. 電源を切る。

電源が切れたら起動媒体を外して電源を入れる。`provision` は続けて次を行う。

10. initrd の SSH で LUKS を解除する。
11. 起動後の SSH に接続する。
12. x86_64 では Secure Boot の有効を確かめ、回復キーと TPM2（PCR 7）の鍵を LUKS に登録する。
    回復キーは一度だけ表示されるため、控えて機器と別に保管する。

Secure Boot が自動で有効にならない機種では、手順 12 の前で終了する。ファームウェア設定で有効にして起動し、
次で残りを行う。initrd が解除を待っていれば解除し、`nix run .#unlock` で解除済みなら手順 11 から続ける。
回復キーが登録済みなら追加せず、TPM2 の鍵は置き換えるため、再実行してよい。

```bash
nix run .#provision -- --resume <host> <address>
```

### 4. 生成物をコミットする

`provision` は次を生成し、`git add --intent-to-add` する。内容を確かめてコミットする。

- `hosts/<host>/hardware-configuration.nix`（手で編集しない）
- `hosts/<host>/ssh_known_hosts`（sshd と initrd のホスト公開鍵）

以降の変更は `nixos-rebuild switch --target-host` 等で適用する。

## 機種による違い

| 項目 | `agentbox-x86-64-pc` | `agentbox-aarch64-rpi5` |
|---|---|---|
| 起動媒体 | `nix build .#installer-iso`（メイン PC でビルド可） | `nix build .#packages.aarch64-linux.installer-rpi5`（aarch64 のビルド環境が必要） |
| システムのビルド場所 | メイン PC（`--build-on auto`） | メイン PC で aarch64 をビルドできなければ導入先 |
| Secure Boot | 導入時に鍵を生成・登録 | なし |
| LUKS の解除 | TPM2 で自動 | 起動ごとに `nix run .#unlock` |
| initrd の NIC ドライバ | `r8169`・`igc`・`igb`・`e1000e`・`virtio_net` | `macb` |

Raspberry Pi 5 のカーネルとファームウェアは nixos-raspberrypi から取得する。nixpkgs は本リポジトリの rev に
揃え、配布元のバイナリキャッシュは使わない（`trustCaches = false`）。このためカーネルはソースからビルドする。

- 起動媒体: メイン PC で `boot.binfmt.emulatedSystems = [ "aarch64-linux" ];` を有効にする
  （カーネルのビルドに数時間）か、aarch64 のリモートビルダを用意する。
- 導入先のシステム: メイン PC でビルドできなければ導入先でビルドする（1 時間以上）。

EEPROM の起動順序に NVMe がない場合は、Raspberry Pi OS 等で `rpi-eeprom-config` により `BOOT_ORDER` に `6` を加える。

## 起動時の LUKS 解除

`agentbox-aarch64-rpi5` と、TPM2 での解除に失敗した `agentbox-x86-64-pc` は、initrd でパスフレーズを待つ。

```bash
nix run .#unlock -- <host> <address>
```

initrd の SSH は `remoteHost.initrdSshPort`（既定 2222）で、`modules/common/ssh-keys.nix` の鍵により root で
接続する。ホスト鍵は `hosts/<host>/ssh_known_hosts` で検証する。

ファームウェア更新などで TPM2 の鍵が使えなくなった場合は [setup.md](setup.md#secure-boot-と-tpm2-自動解除) の
復旧手順に従う。LUKS デバイスは `/dev/disk/by-partlabel/disk-main-luks`。

## 安全上の前提

- 起動媒体のホスト鍵は起動ごとに変わるため、初回接続時の鍵を記録して以降を検証する。導入は信頼できる LAN で行う。
- LUKS のパスフレーズと `user` のパスワードは、ホスト鍵を検証する `provision` の SSH 接続の標準入力で渡す。
  引数・ファイル・Nix store には置かない。ホスト鍵を検証しない nixos-anywhere の接続は、
  秘密情報を含まないディスク初期化スクリプトと閉包の転送にのみ使う。
- sshd と initrd の SSH のホスト鍵は導入先で生成し、秘密鍵は導入先から出さない。
- initrd の SSH ホスト鍵は暗号化しない起動パーティション（ESP / FIRMWARE）に置く。機器を物理的に入手した者は
  この鍵で initrd を装える。機器が第三者の手に渡った後は `unlock` を使わず、回収して確かめる。
- Secure Boot の署名鍵（`/var/lib/sbctl`）は導入先で生成し、LUKS 内に置く。
- `provision` は接続先の `/etc/os-release` の `VARIANT_ID` が `installer` でなければ中止する。

## VM での検証

`agentbox-x86-64-pc` の導入を、Secure Boot（Setup Mode）と TPM2 を持つ QEMU の VM で通しで確かめる。

```bash
nix run .#test-provision
```

作業ツリーを `.work/provision-test/src` に複製し、複製側にだけ検証用の公開鍵を加えて次を行う。

1. 起動媒体をビルドし、`provision` で導入する。
2. 媒体を外して起動し、初回解除と TPM2 への鍵登録を行う。
3. Secure Boot の有効、LUKS の鍵スロット（TPM2・回復キー）、`sbctl verify` による署名を確かめる。
4. 再起動して TPM2 で自動解除されることを確かめる。
5. 起動済みの状態で `provision --resume` を再実行し、鍵スロットが重複しないことを確かめる。
6. TPM2 を外して起動し、`nix run .#unlock` で解除できることを確かめる（Raspberry Pi 5 と同じ経路）。

KVM がない環境では TCG で 1 時間程度かかる。ログは `.work/provision-test/vm/` に残る。

`agentbox-aarch64-rpi5` の導入は、Raspberry Pi 5 固有の部分を除いて aarch64 の VM で確かめる。

```bash
nix run .#test-provision -- agentbox-aarch64-vm
```

`hosts/agentbox-aarch64-vm` は検証専用の構成。`agentbox-aarch64-rpi5` と同じモジュールを使い、
カーネルと起動方式だけを QEMU の `virt` マシン（UEFI、TPM2 なし）向けにする。systemd-boot は
`/boot/firmware` に置く。aarch64 の ISO（`packages.aarch64-linux.installer-iso`）で起動した VM に
`provision` で導入し、次を確かめる。

1. initrd の SSH による初回解除。
2. aarch64 で起動、`/boot/firmware` が vfat、initrd の SSH ホスト鍵の配置、ルートが LUKS 上、
   鍵スロットはパスフレーズのみ。
3. 起動済みの状態での `provision --resume` の再実行（解除を省いて完了する）。
4. 再起動後の `nix run .#unlock` による解除。

aarch64 のビルド環境が必要（x86_64 の NixOS では `boot.binfmt.emulatedSystems = [ "aarch64-linux" ];`）。
カーネルは公式のバイナリキャッシュから取得し、構成固有の生成物だけをエミュレーションでビルドする。
VM は TCG で動くため、`agentbox-x86-64-pc` より時間がかかる。

次の Raspberry Pi 5 固有の部分は実機でのみ確かめられる。

- EEPROM のブートローダが FIRMWARE の `config.txt` を読み、カーネルを起動する経路
- Raspberry Pi 向けカーネル（`linux_rpi-bcm2712`）と NVMe からの起動
- 内蔵有線 NIC（`macb`）による initrd のネットワーク

## 新しいホストの追加

1. `hosts/agentbox-x86-64-pc/`（x86_64）か `hosts/agentbox-aarch64-rpi5/`（Raspberry Pi 5）の `default.nix` を
   複製し、`networking.hostName` と必要なら `agentDisk.device` を変える。ホスト名は
   [対象ホストと構成](#対象ホストと構成)の規則に従う。
2. `hardware-configuration.nix` は仮の内容のまま置く（`provision` が置き換える）。`ssh_known_hosts` は複製しない。
3. `flake.nix` の `nixosConfigurations` に `<host> = mkAgentHost "<host>";` か `<host> = mkPiHost "<host>";` を加える。
4. 導入手順に従う。
