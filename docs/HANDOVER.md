# nixos-config 引き継ぎ資料

本書は未完了の作業と現状固有のメモを記録する。恒久的な規約は [AGENTS.md](../AGENTS.md)、導入・復旧手順は [docs/setup.md](setup.md) を参照する。e14 の導入が完了した時点で削除する予定である。

## 1. ホスト状況

| ホスト | 機種 | 状態 |
|---|---|---|
| o25l | HP OMEN 25L（RTX 2070 SUPER） | 導入完了（LUKS2 + btrfs、GNOME、NVIDIA、`/scratch`・`/archive`、Secure Boot + TPM2、CI、各種 CLI・仮想化環境） |
| e14 | ThinkPad E14 | 未導入（Wi-Fi 省電力無効が必要） |

### o25l のディスク構成

| 機種 | 構成 | マウント先 |
|---|---|---|
| KIOXIA EXCERIA PLUS G2（2TB NVMe） | ESP（label `boot`）＋ LUKS2 内 btrfs（label `nixos`） | `/boot`, `/`, `/home`, `/nix` |
| KIOXIA EXCERIA G2（2TB NVMe） | LUKS2（label `scratch-luks`）＋ btrfs（label `scratch`） | `/scratch` |
| TOSHIBA DT01ACA200（2TB HDD） | LUKS2（label `archive-luks`）＋ btrfs（label `archive`） | `/archive` |

※ NVMe のデバイス番号（`nvme0n1` / `nvme1n1`）は起動ごとに入れ替わり得るため、操作時は `/dev/disk/by-id/` または `/dev/disk/by-label/` を使う。

## 2. 現状固有のメモ（o25l）

### 日本語入力（US 配列）

- 切替キーは `Ctrl+Space`（逆送り `Shift+Ctrl+Space`）。VS Code の候補表示と競合するため、必要に応じて VS Code 側を別キーへ振り直す。
- JIS 配列のホストを追加する場合は `mozc-on` 回避が不要になるため、入力ソース設定をホスト側で上書きできる形へ分離する。

### ディスプレイ構成と既知の問題

モニタ 3 台（論理サイズはいずれも 2560x1440）。設定は GNOME が `~/.config/monitors.xml` に保持する。

| コネクタ | 機種 | モード | 位置 | scale |
|---|---|---|---|---|
| DP-2 | ASUS VG27A | 2560x1440@59.951 | (0, 960) | 1 |
| DP-3 | EIZO EV2785 | 3840x2160@29.981 | (2560, 0) | 1.5 |
| 不定（DP-4 / None-2） | EIZO EV2785 | 3840x2160@60 | (2560, 1440) primary | 1.5 |

primary 側 EIZO のコネクタ名が起動ごとに変わる（USB-C / DP-alt または MST 経由による `Unknown-*` / `None-2` 揺らぎ）。暫定的に複数コネクタ名のブロックを `monitors.xml` に置いているが、恒久対策には DisplayPort 直結が必要である（DP-3 が 30Hz に留まる帯域制約の解消も兼ねる）。

## 3. 残作業

### 3.1 e14 の追加

1. `modules/nixos/laptop.nix` を作成する（`networking.networkmanager.wifi.powersave = false;` 等）。
2. e14 実機で生成した `hardware-configuration.nix` を `hosts/e14/` へ配置し、`base.nix`・`desktop/gnome.nix`・`japanese.nix`・`laptop.nix`・`secureboot.nix` を imports する。
3. [docs/setup.md](setup.md#secure-boot-と-tpm2-自動解除) の手順で Secure Boot を有効化し、TPM2 は `--tpm2-with-pin=yes` 付きで登録する（リカバリキー作成、既存パスフレーズ維持）。

### 3.2 ディスプレイ構成の恒久対策（o25l・物理作業）

primary 側の EIZO EV2785 を DisplayPort で直結し、コネクタ名の安定および DP-3 の 3840x2160@60 出力を確認する。

### 3.3 AI Desktop App（cooldown 7 日待ち）

- **Antigravity GUI**: `pkgs.antigravity` 1.23.2 は同梱 TLS 証明書の期限切れで無応答になる。cooldown 経過後の Antigravity App を digest 固定（`nix store prefetch-file`）で置き換える。
- **ChatGPT / Codex Desktop**: `nixpkgs` の `chatgpt` は darwin 専用。cooldown 経過後に公式 apt の `.deb` を digest 固定で追加する。

### 3.4 将来検討

- `services.openssh.enable`（公開鍵認証のみ）による他ホストからの接続
- sops-nix（age）による秘密情報管理
- disko によるディスク構成の宣言化、impermanence
