# セットアップ・復旧手順

実機向けの導入・運用・復旧手順をまとめる。

- [新規ホストの初期導入](#新規ホストの初期導入clone初回適用)
- [GPD MicroPC 2（gmp2）の初期導入とファームウェア設定](#gpd-micropc-2gmp2の初期導入とファームウェア設定)
- [データ用ディスクの初期化（o25l）](#データ用ディスクの初期化o25l)
- [Secure Boot と TPM2 自動解除](#secure-boot-と-tpm2-自動解除)
- [ホスト間リモート接続（オンデマンド SSH・ファイル転送・RDP）](#ホスト間リモート接続オンデマンド-sshファイル転送rdp)
- [Tailscale クライアント接続（外向き専用・露出最小）](#tailscale-クライアント接続外向き専用露出最小)

## 新規ホストの初期導入（clone〜初回適用）

NixOS の初期インストール直後（`git` および Flakes 未有効化）から本リポジトリを適用する手順である。

### 1. リポジトリを取得する

```bash
mkdir -p ~/repos
nix-shell -p git --run 'git clone https://github.com/sabas0ba/nixos-config.git ~/repos/nixos-config'
cd ~/repos/nixos-config
```

プライベートリポジトリの場合は `nix-shell -p git gh` で一時認証するか、SSH 鍵を登録して SSH URL で clone する。

### 2. 作業用シェル（`bootstrap`）を起動する

```bash
nix --extra-experimental-features 'nix-command flakes' develop .#bootstrap
```

`agy`・`google-chrome-stable`・`vim`・`git`・`gh`・`yk-vault`・`env-help`・検証ツール一式が `PATH` に入り、`modules/common/telemetry.nix` の環境変数も設定される。単一ツールのみ起動する場合は `nix --extra-experimental-features 'nix-command flakes' run .#<name>`（`help`・`yk-vault`・`antigravity-cli`・`google-chrome`・`vim`）を使う。

### 3. ホスト定義を追加する（既存ホストなら手順 4 へ）

- `/etc/nixos/hardware-configuration.nix` を `hosts/<host>/hardware-configuration.nix` へコピーする。
- `hosts/o25l/default.nix` を参考に `hosts/<host>/default.nix` を作成し、必要な `modules/nixos/*`・`networking.hostName`・`system.stateVersion` を記述する。`secureboot.nix` は初回起動確認後に追加する。
- ディスク暗号化ありでインストールした場合は、`/etc/nixos/configuration.nix` の `boot.initrd.luks.devices` を `hosts/<host>/default.nix` へ転記する。
- `flake.nix` の `nixosConfigurations` に `<host> = mkHost "<host>";` を追加する。

### 4. 検証して初回適用し、再起動する

Flake は git 追跡対象のみを読むため、新規ファイルは必ず `git add` する。

```bash
git add hosts/<host> flake.nix
nix --extra-experimental-features 'nix-command flakes' flake check
sudo nixos-rebuild boot --flake .#<host>
```

再起動後、`git`・Flakes・Home Manager・coding agent 共通規約・グローバル `gitleaks` pre-commit hook が有効になる。

## GPD MicroPC 2（gmp2）の初期導入とファームウェア設定

`hosts/gmp2/` は最初から `modules/nixos/secureboot.nix`（Lanzaboote）を有効にしている。真っさらな実機に NixOS を初期インストールした直後は、以下の順序で実機のハードウェア構成と Secure Boot 署名鍵を準備してから初回適用する。

### 1. 実機のハードウェア構成を反映して初回適用する

1. `/etc/nixos/hardware-configuration.nix` で `hosts/gmp2/hardware-configuration.nix`（導入前の仮構成）を上書きする。
2. ディスク暗号化（LUKS）ありでインストールした場合は、`hosts/o25l/default.nix` と同様に `hosts/gmp2/default.nix` へ `boot.initrd.luks.devices."luks-<uuid>".crypttabExtraOpts = [ "tpm2-device=auto" ];` を追記する。
3. Lanzaboote が参照する署名鍵（`/var/lib/sbctl`）を生成してから `nixos-rebuild boot` を実行する。

```bash
git add hosts/gmp2
nix --extra-experimental-features 'nix-command flakes' flake check
sudo nix --extra-experimental-features 'nix-command flakes' run '.#nixosConfigurations.gmp2.pkgs.sbctl' -- create-keys
sudo nixos-rebuild boot --flake .#gmp2
```

4. Secure Boot 無効のまま再起動して Lanzaboote UKI での起動を確認した後、[Secure Boot と TPM2 自動解除](#secure-boot-と-tpm2-自動解除)の手順 3〜5（Setup Mode への切替・鍵登録・Secure Boot 有効化・リカバリキーと TPM2 の登録）を実施する。

### 2. ファームウェア・ハードウェア設定の確認事項

- **BIOS 版数と更新の注意**: 以前公開された BIOS v2.17（`BIOS_M2_V2.17_GPD.exe`）は、書換完了後の給電・起動不能（文鎮化）の不具合報告により GPD 公式配布ページから取り下げられている。外部ミラー等に残っている v2.17 は適用せず、出荷時 BIOS（v2.15・v2.18 等、初期版の Secure Boot 鍵管理不具合は修正済み）のまま運用する。GPD 本体は `fwupd`（LVFS）非対応である。
- **UEFI BIOS 設定項目**:
  - **バッテリー充電上限・バイパス給電**: OS 側ではなく UEFI BIOS の `Main > OEM System Configuration` でハードウェア制御する。
  - **TDP・Fast Boot**: 静音・低発熱で運用する場合は TDP を既定の 15W から 6W または 8W（静音ファンモード対応）へ変更できる。スリープ復帰の安定性向上のため `AMI Fast Boot` は `Disabled` を推奨する。
- **画面回転（`DSI-1`）**: 内蔵 7 インチ液晶はネイティブ縦型パネルのため、`boot.kernelParams` の `fbcon=rotate:1` と `video=DSI-1:panel_orientation=right_side_up` でコンソール・GDM・GNOME Wayland を横向きに補正している。自動回転は `hardware.sensor.iio.enable = true` で有効化しつつ既定でロック（`orientation-lock = true`）しているため、タブレット形状で自動回転を使う場合は GNOME 右上のクイック設定から「自動回転」を切り替える。
- **タッチパネルと物理マウスボタンの補正**:
  - 出荷時 BIOS（v2.15 等）でスリープ復帰後にタッチパネル（Ilitek `i2c-ILTP7807:00`）が無応答になる事象は、`gmp2-touchscreen-resume.service` による `i2c_hid_acpi` ドライバの再バインドで自動回復させている。
  - 内蔵タッチパッド（`ALPS0001:00 36B6:C001 Touchpad`）が `INPUT_PROP_BUTTONPAD` を誤報告して独立した物理マウスボタン（左・中・右クリック）が効かなくなる事象は、`/etc/libinput/local-overrides.quirks` で補正している。
- **指紋センサ（`MAFP8800`）**: 電源ボタン一体型の指紋センサは SPI 接続（`spi-MAFP8800:00` / `MODALIAS=acpi:MAFP8800:`）の Microarray 製であり、標準 `libfprint` 未収録のため `pkgs/libfprint-mafp8800.nix`（upstream MR !580 を固定コミット・SHA256 で組み込み）と `options spidev bufsiz=32768`（20,480 バイトの 1 フレーム一括転送用）で有効化している。初回登録開始直後の 1〜2 秒は背景フレームの自動キャリブレーション（`/var/lib/fprint/mafp_calibration` へ保存）が行われるため、`Enrolling` 表示が出るまではセンサに触れずに待つ。キャリブレーションをやり直す場合は `sudo systemctl stop fprintd && sudo rm -f /var/lib/fprint/mafp_calibration` を実行する。

## データ用ディスクの初期化（o25l）

`/scratch`・`/archive` は LUKS2 + btrfs で構成し、`crypttab` ではラベル（`scratch-luks` / `archive-luks`）で参照する。起動ごとに `nvme0n1` / `nvme1n1` の番号が入れ替わり得るため、操作前に必ず対象ディスクを `/dev/disk/by-id/` で確認する。

```bash
lsblk -o NAME,SIZE,FSTYPE,LABEL,MODEL,MOUNTPOINTS
ls -l /dev/disk/by-id/
```

対象ディスクごとに以下を 1 コマンドずつ実行する（破壊的操作）。

```bash
sudo wipefs -a /dev/disk/by-id/<対象ディスク>
sudo cryptsetup luksFormat --label <luks-label> /dev/disk/by-id/<対象ディスク>
sudo cryptsetup open /dev/disk/by-id/<対象ディスク> <name>
sudo mkfs.btrfs -L <fs-label> /dev/mapper/<name>
sudo cryptsetup close <name>
```

初回マウント後、一般ユーザから書き込む場合は所有権を設定する。

```bash
sudo chown user:users /scratch /archive
```

## Secure Boot と TPM2 自動解除

`modules/nixos/secureboot.nix` を有効化したホストでは、Lanzaboote で署名済み UKI を生成し、`systemd` initrd と TPM2（PCR 7）で LUKS を自動解除する。

### 初回導入手順

#### 1. Secure Boot 鍵を生成する

`nixos-rebuild boot` の前に `/var/lib/sbctl` を用意する。初回は `sbctl` および Flakes が未導入のため、`--extra-experimental-features` を付けて flake 内の固定済みパッケージを使う。

```bash
sudo nix --extra-experimental-features 'nix-command flakes' run '.#nixosConfigurations.<host>.pkgs.sbctl' -- create-keys
```

#### 2. 構成を反映し、署名済み UKI を確認する

```bash
sudo nixos-rebuild boot --flake .#<host>
sudo nix --extra-experimental-features 'nix-command flakes' run '.#nixosConfigurations.<host>.pkgs.sbctl' -- verify
```

この時点では Secure Boot 無効のまま再起動し、`systemd` initrd + Lanzaboote UKI で起動できることを確認する。

- 補足: `/boot/EFI/nixos/` 配下に旧 `systemd-boot` 由来の未署名カーネルが残ることがあるが、Lanzaboote は `/boot/EFI/Linux/` の署名済み UKI を起動するため無視してよい。

#### 3. UEFI を Setup Mode にし、鍵を登録する

1. `systemctl reboot --firmware-setup` で UEFI 画面へ入り、Secure Boot キーを消去して Setup Mode にする。
   - AMI UEFI（Aptio 5.27 等）で `Reset to Setup Mode` や `PK` 削除が同一セッション内で効かない場合は、次の 2 段階で行う。
     1. `Security > Secure Boot` で `Secure Boot: Disabled`、`Secure Boot Mode: Custom`、`Key Management > Factory Key Provision: Disabled`（ある場合）を設定し、一度 **Save Changes and Exit** して UEFI に入り直す。
     2. 再度 `Key Management` を開き、`Platform Key (PK)` → `Delete`（確認ダイアログで明示的に `Yes`）を実行し、画面上の `System Mode` 表記が変わらなくても **Save Changes and Exit** で起動する。
2. Secure Boot 無効のまま NixOS を起動し、鍵を登録する。

```bash
sudo sbctl status
sudo sbctl enroll-keys --microsoft --firmware-builtin
```

- 補足: Option ROM やマザーボード内蔵証明書を保持するため `--microsoft --firmware-builtin` を指定する（非対応機種では `--microsoft` のみ）。
- 補足: `PK` のみ削除したことで既存の `KEK`・`db` が `efivarfs` 上に残り、`File is immutable` で失敗する場合は、flake 内の `e2fsprogs` で immutable 属性（`i`）を解除してから再実行する。

```bash
sudo nix shell '.#nixosConfigurations.<host>.pkgs.e2fsprogs' -c chattr -i \
  /sys/firmware/efi/efivars/KEK-8be4df61-93ca-11d2-aa0d-00e098032b8c \
  /sys/firmware/efi/efivars/db-d719b2cb-3d3a-4596-a3bc-dad00e67656f
```

#### 4. Secure Boot を有効化する

1. Secure Boot 無効のまま一度再起動し、`sudo sbctl status` で `Setup Mode: Disabled` を確認する（AMI UEFI 等では鍵登録後、再起動まで `Setup Mode` 表示が更新されないことがある）。
2. UEFI 画面へ入り、鍵のリセットには触れず Secure Boot のみを **Enabled**（モード選択があれば **Custom**）にして再起動する。
3. 起動後に `bootctl status` で `Secure Boot: enabled (user)` を確認する。

#### 5. リカバリキーと TPM2 を登録する

Secure Boot 有効化後（PCR 7 確定後）に、各 LUKS デバイスへ登録する。既存のパスフレーズスロットは残す。

```bash
# リカバリキーを作成し、安全なオフライン保管先へ控える
sudo systemd-cryptenroll --recovery-key <luks-device>

# TPM2 登録（持ち出し時の起動前 PIN を追加する場合は --tpm2-with-pin=yes を付与）
sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 <luks-device>
```

### 復旧手順（TPM2 自動解除が失敗した場合）

UEFI 更新や Secure Boot 鍵の変更で PCR 7 が変わると自動解除は失敗し、通常のパスフレーズ入力へフォールバックする。

1. 既存のパスフレーズまたはリカバリキーで復号・起動する。
2. 古い TPM2 スロットを差し替えて再登録する（起動前 PIN 併用時は `--tpm2-with-pin=yes` を付与）。

```bash
sudo systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=7 <luks-device>
```

## ホスト間リモート接続（オンデマンド SSH・ファイル転送・RDP）

`modules/nixos/ssh.nix` により、`sshd` は公開鍵認証専用かつ通常停止状態になっている。ファイアウォールの TCP 22 許可も `sshd.service` に連動する（停止中は DROP、再起動でも自動で閉じる）。

`modules/common/ssh-policy.nix` により、GitHub への接続を除き、サーバ・クライアント双方で認証鍵・ホスト鍵は **ECDSA P-384 / P-521 のみ**許可し、Ed25519・NIST P-256・RSA は拒否する（鍵交換は `mlkem768x25519-sha256` 優先）。`modules/home/ssh.nix` の `ssh-keygen` ラッパーにより、非推奨アルゴリズムでの鍵生成も抑止する。

### 1. リモート接続用 SSH 鍵の登録（YubiKey PIV・初回のみ）

秘密鍵はホストのディスクに置かず、YubiKey の PIV 機能（Slot 9e / `ECCP384`）内部で生成してハードウェアに拘束する。Slot 9e は `yk-vault`（`age-plugin-yubikey` が使う retired スロット）と競合しない。

PIN 入力を省略して「YubiKey が接続されており、物理タッチしたときのみ認証を通す」設定とする（連続接続で 15 秒間タッチをキャッシュしたい場合は `--touch-policy cached` を指定する）。主系・予備の YubiKey それぞれで実行し、出力された公開鍵を `modules/common/ssh-keys.nix` へ追記して適用する。

```bash
# 1. YubiKey PIV Slot 9e に ECCP384 鍵を生成する（PIN 不要・タッチ必須）
ykman piv keys generate --algorithm ECCP384 --pin-policy never --touch-policy always \
  9e "$XDG_RUNTIME_DIR/yubikey-ssh-9e.pem"

# 2. OpenSC PKCS#11 から認識できるよう自己署名証明書を Slot 9e へ格納する
ykman piv certificates generate --subject "CN=ssh-remote" \
  9e "$XDG_RUNTIME_DIR/yubikey-ssh-9e.pem"

# 3. OpenSSH 形式の公開鍵（ecdsa-sha2-nistp384）を表示し、一時公開鍵ファイルを削除する
ssh-keygen -i -m PKCS8 -f "$XDG_RUNTIME_DIR/yubikey-ssh-9e.pem"
rm -f "$XDG_RUNTIME_DIR/yubikey-ssh-9e.pem"
```

※ PIV 未初期化の YubiKey は先に `docs/yubikey-vault.md` の手順 2 で PIN・PUK・Management Key を変更しておくこと。

#### GitHub への接続

`github.com`・`gist.github.com`・`ssh.github.com` には、`modules/common/ssh-policy.nix` の `github` による専用設定を適用する。ホスト鍵は GitHub が公開する RSA-3072 に固定し、`~/.ssh/known_hosts` は参照しない。GitHub がホスト鍵を更新した場合は接続が失敗するため、[公式の指紋](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/githubs-ssh-key-fingerprints)を確認して `hostKey` を更新する。

認証鍵は YubiKey の P-384 公開鍵を GitHub に登録して使用する。既存の Ed25519 鍵も移行が終わるまで使用できる。移行後は GitHub の登録から Ed25519 鍵を削除し、`github.pubkeyAcceptedAlgorithms` から `ssh-ed25519` を除く。

```bash
# 登録する公開鍵は手順 1 の 3 で表示した ecdsa-sha2-nistp384 の行を使う
gh ssh-key add <公開鍵ファイル> --title yubikey-piv-9e --type authentication
ssh -T git@github.com
```

### 2. 受け側ホストで一時的に SSH を開く

```bash
sudo systemctl start sshd
# 使い終わったら閉じる
sudo systemctl stop sshd
```

### 3. 接続・ファイル転送

Avahi mDNS と `~/.ssh/config`（`PKCS11Provider` に OpenSC を指定済み）により、YubiKey を接続した状態で `o25l` / `gmp2` の短い名前で接続できる。接続時に YubiKey が点滅したらタッチする。

```bash
# SSH 接続
ssh o25l

# ファイル転送（rsync）
rsync -avz <src> o25l:<dst>

# リモートディレクトリのマウント（sshfs）
sshfs o25l:/archive ~/mnt
```

### 4. オンデマンド RDP（SSH トンネル経由）

`modules/nixos/desktop/gnome.nix` で GNOME Remote Desktop（デスクトップ共有）と専用ヘルパー `rdp-share` を提供しつつ、セキュリティ境界を `sshd` と揃えている。なお、NixOS の既知不具合（nixpkgs #361163 / GNOME Control Center #3281）により GNOME 設定の「リモートデスクトップ」UI は表示されないため、`rdp-share` から開閉する。

- **ファイアウォール**: TCP/UDP `3389` は開放せず、SSH トンネル（loopback）経由でのみ到達可能とする。
- **Remote Login 無効**: ログイン画面からの RDP（system の `gnome-remote-desktop.service`）は自動起動しない。
- **機密情報を残さない**: `rdp-share on` は自己署名 TLS 証明書・秘密鍵を `$XDG_RUNTIME_DIR/gnome-remote-desktop/`（tmpfs、メモリ上のみ）へ一時生成し、接続パスワードも毎回ワンタイム生成する。`rdp-share off` およびセッション開始時の `gnome-remote-desktop-reset.service` で RDP 無効化・`grdctl rdp clear-credentials`・一時鍵削除を一括実行するため、ディスク・keyring の双方に機密情報を残さない。

#### 受け側ホストの操作

```bash
# 使うとき: SSH を起動し、RDP デスクトップ共有を有効化する（表示されるワンタイム PW を使う）
sudo systemctl start sshd
rdp-share on

# 使い終わったら閉じる（再ログイン・再起動時にも自動で両方 OFF・機密消去される）
rdp-share off
sudo systemctl stop sshd
```

※ 閲覧専用で開く場合は `rdp-share on --view-only` を使用する。GNOME のデスクトップ共有は、受け側が画面ロック状態になると接続できない（または切断される）ため、接続中の自動画面ロックに注意する。

#### 接続元からの接続（Remmina：SSH トンネル内蔵）

`modules/home/stacks/remote.nix` の `remmina` でプロファイルを作成しておくと、毎回 `ssh -L` を手動実行せずに接続できる。パスワードは毎回ワンタイム生成されるため、プロファイル側には保存せず接続時に入力する。

- **基本タブ**: プロトコル `RDP`、サーバ `127.0.0.1:3389`、ユーザ名 `user`（パスワードは空欄にし接続時にワンタイム PW を入力）。
- **SSH トンネルタブ**: 「SSH トンネルを有効にする」を ON、接続先（カスタム）に `o25l`、ユーザ名 `user` を設定する（PKCS#11 経由で YubiKey 認証を利用する場合は、下の手動 SSH トンネルを使用する）。

#### 接続元からの接続（GNOME Connections：手動 SSH トンネル）

```bash
# SSH トンネルを張る
ssh -N -L 13389:127.0.0.1:3389 o25l

# 別ターミナルまたは GUI から GNOME Connections で接続する
gnome-connections rdp://127.0.0.1:13389
```

## Tailscale クライアント接続（外向き専用・露出最小）

`modules/nixos/tailscale.nix` により、クライアント端末（`o25l`・`gmp2`）は接続先 LAN や自ホストを外部・他ノードへ露出しない外向き専用構成になっている。

- **待ち受けポート非開放**: `services.tailscale.openFirewall = false` により、ローカル LAN や公衆 Wi-Fi 側へ `UDP 41641` を開放しない（外向き UDP NAT traversal および DERP 中継のみで通信する）。
- **Tailnet 側からの着信遮断**: `networking.firewall.trustedInterfaces` に `tailscale0` を追加しないため、Tailnet 内の他ノードから開始される着信接続もホスト側ファイアウォールで遮断する。
- **ローカル LAN の非転送**: `useRoutingFeatures = "none"`（IP forwarding 無効）および `--accept-routes=false` により、接続先 LAN を Tailnet へ引き込まず、他ノードからの広報経路も受け入れない。
- **不要機能とログ送信の抑止**: Tailscale SSH サーバ（`--ssh=false`）、Taildrop（`TS_DISABLE_TAILDROP=true`）、upstream への継続ログ送信（`TS_NO_LOGS_NO_SUPPORT=true`）をすべて無効化している。

### 初回ログインと接続手順

`autogroup:admin`（Owner）権限で Tailscale SSH の接続元になるため、`--advertise-tags` は付与せず通常のユーザログインで参加する（タグを付与するとユーザ identity が外れ `autogroup:admin` から除外される）。

```bash
# 1. Tailnet への認証を開始する（表示される URL をブラウザで開いて Owner アカウントで認証）
sudo tailscale up

# 2. Tailscale Admin Console (Machines) で自端末（および接続先ノード）を Approve する

# 3. 接続状態と MagicDNS ピアを確認する
tailscale status

# 4. 対象ノードへ接続する（Tailscale SSH check モードの場合はブラウザ再認証が要求される）
ssh ops@<node-name>
```

一時的に切断する場合は `sudo tailscale down`、ノード登録自体を解除する場合は `sudo tailscale logout` を実行する。
