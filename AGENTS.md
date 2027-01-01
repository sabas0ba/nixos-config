# AGENTS.md

本リポジトリで作業する coding agent 向けの指示。Claude Code を含むすべての agent に適用する。

本リポジトリは `sabas0ba/dotfiles` への依存を持たず独立して管理する。利用者共通の coding agent 規約は [modules/home/agents/codex/AGENTS.md](modules/home/agents/codex/AGENTS.md) に置く。競合時は利用者の明示的な指示、本ファイル、利用者共通規約の順に優先する。

## 目的

複数ホスト（o25l, gmp2）の環境を NixOS（flakes + home-manager）で宣言的に管理する。環境の汚染を防ぎ、買い替えや再インストール時の再構築を容易にする。

リポジトリは公開する前提で扱う。現時点では private だが、漏洩しても問題ない内容のみを置く。

## 構成

```
flake.nix                        入力（rev 固定）、nixosConfigurations、devShell、checks の定義
flake.lock                       入力の解決結果
hosts/<host>/default.nix         imports の選択、hostName、stateVersion、LUKS 設定
hosts/<host>/hardware-configuration.nix
modules/common/telemetry.nix     telemetry・データ収集無効化の環境変数一覧（単一情報源）
modules/common/ssh-keys.nix      リモート接続用の公開鍵一覧（ssh.nix・installer.nix・remote-host.nix が参照）
modules/common/ssh-policy.nix    SSH 暗号アルゴリズムポリシーと公開鍵強度検証（単一情報源）
modules/common/yubikey-recipients.nix YubiKey PIV（age-plugin-yubikey）の公開鍵（recipient）一覧
modules/disko/luks-btrfs.nix     リモート導入ホストのディスク構成（起動パーティション + LUKS + btrfs、disko）
modules/nixos/avahi.nix          据え置きデスクトップ向けの Avahi（mDNS / UDP 5353、必要なホストのみ imports）
modules/nixos/base.nix           全ホスト共通（nix 設定、boot、locale、user、NetworkManager、zram、nix-ld、/etc/codex/config.toml）
modules/nixos/telemetry.nix      telemetry 無効化の system 層（pam_env の環境変数、VS Code・Chrome の管理ポリシー、ホスト単位の除外 option telemetry.excludeVariables。base.nix が imports）
modules/nixos/desktop/gnome.nix  GDM + GNOME、xkb、printing、PipeWire（差し替え可能な単位）
modules/nixos/firmware-boot-partition.nix 起動パーティションを FIRMWARE（/boot/firmware）にする
modules/nixos/installer.nix      導入用起動媒体（ISO・Raspberry Pi 5 の SD カードイメージ）の共通設定
modules/nixos/gce.nix            GCE の VM 向け設定と取り込み用イメージ（system.build.gceImage、SSH は tailscale0 経由のみ）
modules/nixos/gaming.nix         Steam・Proton-RTSP・gamescope・WiVRn（専用ユーザで隔離、必要なホストのみ imports）
modules/nixos/japanese.nix       ibus + mozc、CJK フォント
modules/nixos/nvidia.nix         NVIDIA ドライバ（必要なホストのみ imports）
modules/nixos/remote-host.nix    画面を接続しないホスト向け（起動時 sshd、initrd の SSH による LUKS 解除）
modules/nixos/secureboot.nix     Lanzaboote による Secure Boot と systemd initrd（TPM2 前提）
modules/nixos/ssh.nix            オンデマンド SSH サーバ（公開鍵認証専用・通常停止）
modules/nixos/vm-variant.nix     ホスト構成を VM として起動するための差分（実機の toplevel は不変）
modules/nixos/virtualisation.nix Docker・Podman・QEMU/KVM・libvirt + virt-manager
modules/home/agents/             coding agent の共通規約、Claude Code 設定、telemetry 無効化
modules/home/cli.nix             bash・vim・tmux・開発 CLI・シリアルコンソール関連
modules/home/mozc/               Mozc の宣言的設定（スペース・数値の半角固定）
modules/home/neovim/             Neovim・Treesitter・LSP・formatter・linter の宣言的設定
modules/home/orca/               Orca の初期設定（初回起動前に一度だけ配置、以後は Orca 側で管理）
modules/home/ssh.nix             SSH クライアント設定・YubiKey PIV（OpenSC PKCS#11）連携・ssh-keygen 弱鍵生成ガード
modules/home/stacks/             用途別ソフトウェアスタック（browser・communication・dev・remote・3dp・vrcdev、および既定無効の media、個別に切替可能）
home/user.nix                    home-manager の構成
pkgs/antigravity.nix             Antigravity アプリ（v2.38.0、agent 管理用デスクトップアプリ）の digest 固定パッケージ
pkgs/antigravity-cli.nix         Antigravity CLI（agy）の digest 固定パッケージ
pkgs/antigravity-ide.nix         Antigravity IDE（v2.7.0）の digest 固定パッケージ
pkgs/bambu-studio.nix            Bambu Studio（v02.09.01.70）の digest 固定 AppImage パッケージ
pkgs/provision/                  nix run .#provision（リモート導入）・nix run .#unlock（起動時の LUKS 解除）
pkgs/proton-rtsp.nix             Proton-RTSP（VRChat 動画プレーヤ向け Proton 派生版）の digest 固定パッケージ
pkgs/env-help/                   nix run .#help・env-help（本環境の運用コマンド・Flake ターゲット一覧）
pkgs/libfprint-mafp8800.nix      Microarray MAFP8800（SPI 指紋センサ）対応を追加した libfprint（MR !580 固定）
pkgs/orca.nix                    Orca（v1.4.290、stablyai/orca の agent 並行運用 IDE）の digest 固定 deb パッケージ
pkgs/starship.nix                Starship（v1.28.0）の digest 固定パッケージ
pkgs/vm-screenshot/              nix run .#vm-screenshot（ホスト VM のデスクトップ画面撮影）
pkgs/vscode.nix                  VS Code（v1.147.0）の digest 固定パッケージ
pkgs/yk-vault/                   nix run .#yk-vault・yk-vault（YubiKey による任意データ・SOPS 暗号化/復旧）
tests/desktop-e2e.nix            GNOME デスクトップ VM E2E テストとスクリーンショット出力
tests/e2e.nix                    NixOS VM E2E テスト（オンデマンド SSH・FW・mDNS・Starship 等）
tests/env-help/                  env-help の出力と flake apps 同期テスト
tests/provision/                 nix run .#test-provision（リモート導入の VM 通し検証、Secure Boot・TPM2）
tests/gce/                       nix run .#test-gce-image（GCE 用イメージの VM 起動検証）
tests/yk-vault/                  yk-vault の暗号化・予備鍵復旧・鍵ローテーション自動テスト
docs/index.md                    アーキテクチャ図解・仕様・流用ガイド（GitHub Pages トップ）
docs/setup.md                    ディスク初期化・Secure Boot / TPM2 導入および復旧手順
docs/remote-setup.md             画面を接続しない機器（agentbox-x86-64-pc・agentbox-aarch64-rpi5）へのリモート導入手順
docs/gce.md                      GCE の VM（agentbox-x86-64-gce）への導入と更新
docs/gaming.md                   ゲーム環境（専用ユーザ・Steam・VRChat・WiVRn）の隔離方針と運用手順
docs/vm.md                       VM・コンテナによる手元検証の手順と再現範囲
docs/yubikey-vault.md            YubiKey（yk-vault / SOPS）の初期設定・暗号化・復旧・鍵ローテーション手順
container/                       home/user.nix を検証する OCI イメージ（home-manager standalone）
.work/                           作業用の一時ファイル置き場（git ignore 対象）
```

## 設計方針

ホストファイルは「どのモジュールを imports するか」を選ぶだけにする。ホスト固有の設定を共通モジュールへ書かない。

共通設定は `lib.mkDefault` で書き、ホスト側で上書きできるようにする。

非 NixOS 環境向けに `homeConfigurations` を将来追加できる構成を保つ。

## 作業規約

応答と文書は日本語、技術文書調とする。

branch を切って作業し、Conventional Commits でコミットする。1 コミット 1 目的とし、環境の更新と構成の変更を混在させない。

`sudo` を伴うコマンド、ディスクの初期化、`nixos-rebuild` の実行前には利用者の確認を取る。

依存（flake input、GitHub Actions）は revision または digest で一意に固定する。ブランチ名による参照は使用しない。外部スクリプトの実行や、パッケージ・依存の追加は事前に確認する。

書き捨てスクリプトや可読性に欠ける長いワンライナーを用いない。手順は文書に明文化する。

一時ファイルは `/tmp` 等のリポジトリ外部ではなく `.work/` に置く。

## 検証

`nix flake check` を唯一の検証入口とする。構成の評価に加え、`nixfmt`（RFC 166）による整形、`statix`、`deadnix` を実行する。CI での検査に頼らず、コミット・push 前に手元で実行して指摘を残さない。作業環境に Nix が未導入で手元実行できない場合は、未検証のまま push せず手元検証の可否や導入方針を利用者へ確認する。検査を通すために検査自体を削除しない。

```bash
nix flake check
nix fmt           # 整形を適用する
nix develop       # 各ツールを個別に実行する場合
```

実機へ適用する前の起動確認には `nix run .#vm-<host>`（ホスト構成の VM）と `nix build .#container-home`（ユーザ環境のコンテナ）を使う。手順と再現範囲は `docs/vm.md` に従う。

ツールは固定済みの nixpkgs から取る。開発シェルの外部へツールを導入しない。

`hardware-configuration.nix` は `nixos-generate-config` の生成物であり、再生成結果と比較できる状態を保つため整形と静的解析の対象外とする。編集せず、変更は他のモジュールで行う。

意味を変えない変更（整形、属性セットの入れ子化）では、`nix build --no-link --print-out-paths '.#nixosConfigurations.<host>.config.system.build.toplevel'` が変更前と同じストアパスを返すことで無変更を確認できる。

適用する場合は、デスクトップ関連の変更では `nixos-rebuild boot` と再起動を使う。確認は `nixos-rebuild list-generations` の先頭世代と、`readlink -f /run/current-system` が新しいストアパスを指していることで行う。

## 既知の注意点

flake は git が追跡しているファイルしか読まない。新規ファイルは必ず `git add` してから評価する。

`flake.nix` はリポジトリ直下に置く（一度 `home/` に誤配置して評価に失敗した）。

`nixos-rebuild build` は適用しない。世代を作らず `./result` の symlink を作るだけである。`boot` は世代を作り次回起動から適用し、`switch` は即時適用する。適用したつもりで `build` を実行すると、再起動しても旧世代のままになる。

GUI セッション中の `nixos-rebuild switch` は GDM を再起動し、セッションごと処理が中断されることがある。デスクトップ関連の変更は `nixos-rebuild boot` と再起動、または TTY から `switch` を実行する。

`sudo nixos-rebuild` がリポジトリ内に root 所有のファイル（`flake.lock` 等）を残すことがある。`nix flake lock` が `Permission denied` で失敗する場合は所有権を確認する。

ホスト名変更後に Chrome が起動しない場合は `~/.config/google-chrome/Singleton*` を削除する。

home-manager は既存ファイルを上書きしない。`backupFileExtension` により `.backup` へ退避される。

`/etc/nixos/` はインストーラ生成物の参照用であり、編集しない。

## 秘密情報の扱い

パスワードハッシュ、Wi-Fi PSK、トークン、秘密鍵をリポジトリに書かない。

秘密情報を Nix 式へ読み込まない（`builtins.readFile` 等は Nix store に平文で残る）。

ディスク UUID 等は秘密ではないが、可能な限りラベル指定とする。

git の identity は `sabas0ba` / `sabas0ba@outlook.com` を使用する。公開リポジトリの履歴に残ることは許容する。
