# nixos-config 引き継ぎ資料

本書は `~/repos/nixos-config` の現在の状況と残作業を記録する。恒久的な規約（目的、構成、設計方針、作業規約、既知の注意点、秘密情報の扱い）は [AGENTS.md](../AGENTS.md) にあり、作業開始前にそちらを読むこと。

本書は残作業がなくなった時点で削除する予定である。

## 1. ホスト

| ホスト | 機種 | 状態 |
|---|---|---|
| o25l | HP OMEN 25L（RTX 2070 SUPER） | NixOS 26.05 導入済み。flake 適用済み |
| e14 | ThinkPad E14（Wi-Fi は省電力無効が必要） | NixOS インストール予定または導入済み、flake 未適用 |

### o25l のディスク

| デバイス | 状態 | 用途 |
|---|---|---|
| nvme0n1（KIOXIA EXCERIA PLUS G2, 2TB） | ESP 1GiB（`/boot`, label `boot`）＋ LUKS2（label `nixos`）内 btrfs（`/`） | OS |
| nvme1n1（KIOXIA EXCERIA G2, 2TB） | 未設定（旧 Windows の NTFS が残存） | `/scratch` 予定 |
| sda（TOSHIBA DT01ACA200, 2TB HDD） | 未設定（旧 NTFS が残存） | `/archive` 予定 |

## 2. 構成に関する補足

構成とモジュールの分担は [AGENTS.md](../AGENTS.md) を参照する。本書では現状に固有の点のみ記録する。

- `flake.nix` の home-manager 設定には `backupFileExtension = "backup"` を入れている。
- ユーザ名は `user`。nixpkgs は `nixos-26.05` 系。
- 追加を予定しているモジュール: `modules/nixos/laptop.nix`（e14 用、`networking.networkmanager.wifi.powersave = false;`）、`modules/nixos/japanese.nix`。

## 3. 完了済み

- o25l に NixOS をインストール（LUKS2 パスフレーズ解除、btrfs、GNOME、LTS カーネル）。
- flake 化して `nixos-rebuild switch --flake .#o25l` が通る状態。
- GNOME（GDM）起動、Chrome・Claude Code を home-manager で導入。
- デスクトップ設定の移植。`/etc/nixos/configuration.nix` から `services.xserver.xkb`、`services.printing`、PipeWire（`services.pulseaudio.enable = false` 込み）、`security.rtkit` を `desktop/gnome.nix` へ、`i18n.*` と `users.users.user.description` を `base.nix` へ移した。`programs.firefox` は不要と判断し移植していない。
- NVIDIA ドライバ。`gnome.nix` に混入していた NVIDIA 設定を `nvidia.nix` へ分離し、o25l の imports で有効化した。世代 6 で `nvidia-smi` 確認済み（RTX 2070 SUPER, driver 595.112.07）。
- `AGENTS.md` と `CLAUDE.md` を追加し、恒久的な規約を本書から移管した。`.gitignore` に `.work/` 等を追加した。
- devShell と `checks` を追加し、`nix flake check` で `nixfmt`・`statix`・`deadnix` を実行するようにした。全ファイルへ `nixfmt` を適用し、`statix` の指摘を解消した。
- flake input をブランチ参照からリビジョン固定へ変更した。
- 日本語入力（`modules/nixos/japanese.nix`、ibus + mozc、CJK フォント）を追加した。
- VSCode と coding agent（codex、antigravity）を `home/user.nix` に追加した。
- `programs.git` を `settings.user.*` へ移し、`nix flake check` の非推奨警告を解消した。
- ディスプレイ配置とメインディスプレイを設定した（下記「ディスプレイ構成」を参照）。世代 7 で再起動後も維持されることを確認した。
- `LICENSE`（Apache-2.0、dotfiles と同一）と `README.md` を追加した。
- gitleaks を `checks` に追加した。履歴全体の走査も実施済み（16 コミット、検出なし）。
- 日本語入力の入力ソースと切り替えキーを home-manager の dconf で宣言した。GNOME の GUI 操作は不要になった（下記「日本語入力の切り替え」を参照）。
- GitHub 操作のため `gh` と `openssh` を追加した。鍵の生成と認証は利用者が各ホストで実施する。
- Antigravity CLI（`agy`）を `pkgs/antigravity-cli.nix` として digest 固定で追加した。`agy --version` が 1.5.19 を返すことを確認した。

## 4. デスクトップアプリの入手性

| 対象 | 状態 |
|---|---|
| Antigravity CLI (`agy`) | 導入済み。IDE とは別プロダクトであり、nixpkgs には無い。`pkgs/antigravity-cli.nix` で digest 固定して取得する（下記「Antigravity CLI の更新」を参照） |
| antigravity（IDE） | 導入済み。nixpkgs 1.23.2。`antigravity` コマンドは IDE の CLI で、`--diff` / `--merge` / `--goto` 等の VSCode 系オプションを持つ。`agy` は含まれない |
| Claude desktop app | **Linux 版が存在しない。** nixpkgs にも無い（`claude-code` 等の CLI 系のみ）。非公式の再パッケージ（Windows 版を展開する community flake）は存在するが、「可能な限り公式 component を選ぶ」規約に反するため採用しない |
| ChatGPT desktop app | **Linux 版が存在しない。** nixpkgs の `chatgpt` は `platforms = [ x86_64-darwin aarch64-darwin ]` で、取得元も OpenAI 配布の `.dmg` である。本ホストには導入できない |

Claude と ChatGPT を GUI で使う場合、現時点の選択肢は Chrome 等のブラウザである。`xdg.desktopEntries` で Chrome の `--app=` を使った起動項目を宣言すれば、単独ウィンドウのアプリとして扱える。採否は未決である。

### 日本語入力の切り替え

| キー | 動作 |
|---|---|
| `Ctrl+Space` | 英数（`xkb us`）⇄ かな（`ibus mozc-on`） |
| `Shift+Ctrl+Space` | 逆送り |
| `F6` / `F7` / `F8` / `F9` / `F10` | 変換中のモード変更（ひらがな / カタカナ / 半角 / 全角英数 / 半角英数） |

xkb レイアウトが `us` のため、JIS のモードキー（半角/全角、変換、無変換、英数、カタカナ/ひらがな）が物理的に存在しない。Mozc の既定キーマップは MS-IME 相当でモード切り替えをこれらのキーに割り当てるため、**Mozc 内部では IME on/off ができない**。

このため engine は `composition_mode` が HIRAGANA 固定の `mozc-on` を使い、入力ソースの切り替え自体を英数 / かなのトグルとしている。`mozc-jp` は起動時のモードが固定されず、DIRECT で入ると US レイアウトではかなに移る手段が無い。

切り替えキーは利用者の指定により `Ctrl+Space` である（GNOME の既定は `Super+Space`）。`Ctrl+Space` は VSCode の候補表示と競合し、GNOME のグローバル binding が先に奪うため、VSCode 側で候補表示を別キーへ振り直す必要がある。

JIS キーボードを使うホストを追加する場合は、この回避は不要であり `mozc-jp` と既定キーで足りる。ホスト間で差が出るため、`home/user.nix` ではなくホスト側で上書きできる形に移すことを検討する。

### Antigravity CLI の更新

公式の導入手順は `curl -fsSL https://antigravity.google/cli/install.sh | bash` であり、外部スクリプトの実行と `~/.local/bin` への配置を伴うため採用していない。同じ artifact を URL と digest で固定している。

版と digest は公式の auto-updater manifest から取る。

```bash
curl -s https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/linux_amd64.json
```

manifest の `version`、`url`、`sha512` を `pkgs/antigravity-cli.nix` に反映する。`sha512` は次のコマンドで SRI 形式へ変換する。

```bash
nix hash convert --hash-algo sha512 --to sri <manifest の sha512>
```

URL に含まれるビルド番号（`1.5.19-4821414830800896` の後半）は version から導出できないため、manifest の `url` をそのまま確認して書き換える。

本 CLI は実行中に背景で自己更新する設計だが、Nix store は読み取り専用のため自己更新は失敗する。版の更新は上記の手順で行う。

tarball 内のバイナリ名は `antigravity` であり nixpkgs の IDE と衝突するため、公式インストーラと同じ `agy` として配置している。

## 5. ディスプレイ構成（o25l）

モニタ 3 台。論理サイズは 3 台とも 2560x1440 である。

| コネクタ | 機種 | serial | モード | 位置 | scale |
|---|---|---|---|---|---|
| DP-2 | ASUS VG27A | L3LMQS055436 | 2560x1440@59.951 | (0, 960) | 1 |
| DP-3 | EIZO EV2785 | 0x0337461f | 3840x2160@29.981 | (2560, 0) | 1.5 |
| 不定 | EIZO EV2785 | 0x03e164ca | 3840x2160@60 | (2560, 1440) primary | 1.5 |

設定は NixOS ではなく GNOME が `~/.config/monitors.xml` に保持する。宣言的管理の
対象外であり、home-manager へ移すかは未検討である。

### レイアウトが再起動で消える問題

EIZO EV2785（serial `0x03e164ca`）の DRM コネクタ名が boot ごとに変わる。
`DP-4` と `None-2`（sysfs 上は `Unknown-2`）の両方が観測されている。GNOME は
コネクタ名を含む `monitorspec` で設定を照合するため、名前が変わると一致せず
既定配置（横一列）に戻り、新しい `<configuration>` ブロックを追記する。
`monitors.xml` に同一構成のブロックが複数溜まるのがその証跡である。

暫定対応として、既知のコネクタ名（`None-2` / `DP-4` / `Unknown-2`）ごとに同一の
配置を定義したブロックを `monitors.xml` に置いた。ただし Mutter が設定を保存する
たびに未使用のブロックは削除されるため、再発した場合は再度追記する必要がある。

`Unknown-*` という名前は、当該モニタが USB-C / DP-alt または MST 経由で接続されて
いることを示す。恒久対策には通常の DisplayPort での直結が必要であり、ハードウェア
側の変更となる。あわせて DP-3 が現在 3840x2160@60 を提供せず 30Hz に留まる点も、
帯域の共有が原因である可能性が高い。

## 6. 残作業（推奨順）

各項目は branch を切って実施し、動作確認後にコミットする。

### 6.1 dotfiles との home 構成の分担

o25l では dotfiles の home-manager 構成が適用されておらず、本リポジトリの `home/user.nix` が唯一の home-manager 構成である。このため dotfiles が `home.file`（`recursive = true`）で配置する agent の規約ファイルが存在しない。確認結果は以下である。

| ファイル | 状態 |
|---|---|
| `~/.codex/AGENTS.md` | 無し |
| `~/.gemini/AGENTS.md` | 無し |
| `~/.claude/CLAUDE.md` | 無し（`~/CLAUDE.md` は存在する） |

codex と antigravity を導入した一方で、利用者共通規約がそれらに読み込まれない状態である。方式を決める必要がある。

- 案 A: dotfiles を flake input（rev 固定）として追加し、`home/.codex` 等の生ファイルのみを `home.file` で配置する。単一情報源を保てる。flake input の追加となるため事前確認が必要。
- 案 B: dotfiles の `nix/home.nix` 全体を読み込む。重複は無いが、WSL 向けなど不要な構成も入る。
- 案 C: 内容を本リポジトリへ複製する。二重管理となり、過去に git identity の記述が齟齬を起こした経緯があるため推奨しない。

### 6.2 データ用ディスク（/scratch, /archive）

インストーラでは触れていない。以下を利用者の確認のうえで実施する（破壊的操作）。

```sh
sudo wipefs -a /dev/nvme1n1
sudo cryptsetup luksFormat --label scratch-luks /dev/nvme1n1
sudo cryptsetup open /dev/nvme1n1 scratch
sudo mkfs.btrfs -L scratch /dev/mapper/scratch

sudo wipefs -a /dev/sda
sudo cryptsetup luksFormat --label archive-luks /dev/sda
sudo cryptsetup open /dev/sda archive
sudo mkfs.btrfs -L archive /dev/mapper/archive
```

`hosts/o25l/default.nix` に追加:

```nix
environment.etc.crypttab.text = ''
  scratch LABEL=scratch-luks none tpm2-device=auto,nofail
  archive LABEL=archive-luks none tpm2-device=auto,nofail
'';
fileSystems."/scratch" = { device = "/dev/mapper/scratch"; fsType = "btrfs";
  options = [ "compress=zstd" "noatime" "nofail" ]; };
fileSystems."/archive" = { device = "/dev/mapper/archive"; fsType = "btrfs";
  options = [ "compress=zstd" "noatime" "nofail" ]; };
```

デバイス名は実行前に `/dev/disk/by-id/` で再確認する。手順は README にも記録する。

### 6.3 公開準備

残るのは CI のみである。`LICENSE`（Apache-2.0）、`README.md`、gitleaks の `checks` への組み込みは完了している。履歴全体の走査も実施済みで、16 コミット時点で検出なしである。

CI は未着手である。`.github/workflows/check.yml` で `nix flake check` と gitleaks（履歴全体）を実行したいが、本リポジトリは dotfiles と違い Dockerfile を持たないため、ランナーへ Nix を導入する action が新たに必要になる。これは新規の外部依存であり、規約に従って事前確認、既知の脆弱性と publish 経路の調査、cooldown の判断を経てから導入する。

- 候補: `cachix/install-nix-action`、`DeterminateSystems/nix-installer-action`
- 代替: dotfiles の `scripts/nix-pin.sh` と同様に、固定した installer を自前で取得して action 依存を増やさない
- `actions/checkout` は dotfiles で既に固定済みの SHA（v4.2.2 = `11bd71901bbe5b1630ceea73d27597364c9af683`）を流用できる

### 6.4 e14 の追加

`hosts/e14/` を作成し、`base.nix`、`desktop/gnome.nix`、`laptop.nix`（＋ `japanese.nix`）を imports する。e14 の `hardware-configuration.nix` と LUKS 設定は e14 で生成されたものを使う。

### 6.5 Secure Boot と TPM2 自動解除（両ホスト）

1. `boot.initrd.systemd.enable = true;`
2. Lanzaboote を導入し、`sbctl` で鍵を作成・登録して Secure Boot を有効化する。
3. `systemd-cryptenroll` で TPM2 を登録する（PCR 7）。o25l は PIN なし、e14 は `--tpm2-with-pin=yes`。全ディスクでリカバリキーも作成する。
4. LUKS のパスフレーズスロットは残す。復旧手順を README に記載する。

### 6.6 ディスプレイ構成の恒久対策

上記「レイアウトが再起動で消える問題」を参照する。EIZO（`0x03e164ca`）を通常の
DisplayPort で直結し、コネクタ名が安定することを確認する。あわせて DP-3 が
3840x2160@60 を提供するかを確認する。

### 6.7 将来検討

- `services.openssh.enable`（公開鍵認証のみ）で他ホストから作業可能にする。
- sops-nix（age、ホスト鍵は ssh-to-age で導出）による秘密情報管理。必要になった時点で導入する。
- disko によるディスク構成の宣言化、impermanence。
