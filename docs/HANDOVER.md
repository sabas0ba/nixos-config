# nixos-config 引き継ぎ資料

本書は `~/repos/nixos-config` の現在の状況と残作業を記録する。恒久的な規約（目的、構成、設計方針、作業規約、既知の注意点、秘密情報の扱い）は [AGENTS.md](../AGENTS.md) にあり、作業開始前にそちらを読むこと。

本書は残作業がなくなった時点で削除する予定である。

## 1. ホスト

| ホスト | 機種 | 状態 |
|---|---|---|
| o25l | HP OMEN 25L（RTX 2070 SUPER） | NixOS 26.05 導入済み。flake 適用済み |
| e14 | ThinkPad E14（Wi-Fi は省電力無効が必要） | NixOS インストール予定または導入済み、flake 未適用 |

### o25l のディスク

| 機種 | 状態 | 用途 |
|---|---|---|
| KIOXIA EXCERIA PLUS G2（2TB NVMe） | ESP 1GiB（`/boot`, label `boot`）＋ LUKS2 内 btrfs（`/`, label `nixos`） | OS |
| KIOXIA EXCERIA G2（2TB NVMe） | LUKS2（label `scratch-luks`）＋ btrfs（label `scratch`）。`hosts/o25l/default.nix` 設定済み | `/scratch` |
| TOSHIBA DT01ACA200（2TB HDD） | LUKS2（label `archive-luks`）＋ btrfs（label `archive`）。`hosts/o25l/default.nix` 設定済み | `/archive` |

※ NVMe のデバイス番号（`nvme0n1` / `nvme1n1`）は起動ごとに入れ替わることがあるため、操作時は `/dev/disk/by-id/` または `/dev/disk/by-label/` を使う。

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
- `gh` を `programs.gh` による宣言的管理へ移行し、短命トークン（`expiring_credentials`）・SSH プロトコル・テレメトリ無効化・更新通知無効化を設定した。
- Coding Agent の利用者共通規約（`~/.codex/AGENTS.md`、`~/.claude/CLAUDE.md`、`~/.gemini/AGENTS.md`）、`~/.claude/settings.json`、および telemetry 無効化（`modules/common/telemetry.nix`、`/etc/codex/config.toml`）を `dotfiles` 非依存で本リポジトリ内（`modules/home/agents/` 等）へ整備した。
- o25l のデータ用ディスク（`/scratch`, `/archive`）を LUKS2 + btrfs（ラベル `scratch-luks` / `archive-luks`）で初期化し、`hosts/o25l/default.nix` と `README.md` へ反映・実機マウントを確認した。
- 公開準備の CI として `.github/workflows/check.yml` を追加した（`actions/checkout` v4.2.2 の SHA 固定、公式 Nix 2.35.3 tarball の SHA256 固定自前導入、`nix flake check` と `gitleaks git` による履歴全体走査）。
- Mozc のスペース・数値入力を半角固定する宣言的設定（`modules/home/mozc/`）を追加し、実機動作を確認した。
- `vim`・`tmux`・`bash` 統合・基本 CLI ツール（`ripgrep`, `fd`, `jq`, `tree`, `fzf`, `bat`, `direnv`, `nix-direnv`, `zellij`, `byobu`, `curl`, `unzip`, `zip`, `lazygit`, `ghq`）およびシリアルコンソール関連（`tio`, `picocom`, `minicom`、`dialout` グループ）を追加した。
- 仮想化・コンテナ環境モジュール（`modules/nixos/virtualisation.nix`: Docker・Podman・QEMU/KVM・libvirtd・virt-manager・swtpm・Spice USB パススルー）を追加し、o25l で有効化した。
- o25l へ Lanzaboote（`v1.1.0`・`modules/nixos/secureboot.nix`）と `systemd` initrd を導入し、`sbctl enroll-keys --microsoft --firmware-builtin` で Secure Boot（`enabled (user)`）を有効化した。全 3 ディスク（OS `/`・`/scratch`・`/archive`）にリカバリキーと TPM2（PCR 7・PIN なし）を登録し、再起動時のパスフレーズ省略による自動解除を確認した。
- GitHub へ private リポジトリ（`origin`）として push し、構成を退避した。
- GNOME へ `Tiling Assistant`（Windows 互換の `Super+矢印` 四隅スナップ）および `Super+D`（デスクトップ表示）・`Super+E`（ファイルマネージャ起動）を追加した。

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

### 6.1 e14 の追加

`hosts/e14/` を作成し、`base.nix`、`desktop/gnome.nix`、`laptop.nix`（＋ `japanese.nix`）を imports する。e14 の `hardware-configuration.nix` と LUKS 設定は e14 で生成されたものを使う。

### 6.2 Secure Boot と TPM2 自動解除（e14）

o25l は完了済み。e14 追加時に以下を実施する（手順・復旧手順は `README.md` に記載済み）。

1. `hosts/e14/default.nix` で `modules/nixos/secureboot.nix` を imports し、LUKS デバイスに `crypttabExtraOpts = [ "tpm2-device=auto" ];` を付与する。
2. `sbctl` で鍵を作成・登録して Secure Boot を有効化する。
3. `systemd-cryptenroll` でリカバリキーと TPM2（PCR 7、`--tpm2-with-pin=yes`）を登録し、既存のパスフレーズスロットを残す。

### 6.3 ディスプレイ構成の恒久対策

上記「レイアウトが再起動で消える問題」を参照する。EIZO（`0x03e164ca`）を通常の
DisplayPort で直結し、コネクタ名が安定することを確認する。あわせて DP-3 が
3840x2160@60 を提供するかを確認する。

### 6.4 将来検討

- `services.openssh.enable`（公開鍵認証のみ）で他ホストから作業可能にする。
- sops-nix（age、ホスト鍵は ssh-to-age で導出）による秘密情報管理。必要になった時点で導入する。
- disko によるディスク構成の宣言化、impermanence。
