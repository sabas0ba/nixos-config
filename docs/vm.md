# VM・コンテナによる手元検証

実機へ `nixos-rebuild` する前に、構成を手元で起動して確かめるための手順である。用途に応じて次の 3 つを使い分ける。

| 手段 | 対象 | 入口 | 主な用途 |
|---|---|---|---|
| ホスト VM | `nixosConfigurations.<host>` 全体 | `nix run .#vm-<host>` | GNOME・systemd ユニット・Home Manager を含むホスト構成を実際に起動して触る |
| ユーザ環境コンテナ | `home/user.nix`（CLI 部分） | `nix build .#container-home` | シェル・git・agent 設定などユーザ環境の差分を短時間で確かめる |
| E2E テスト | `tests/e2e.nix` | `nix build .#vm-e2e` | オンデマンド SSH・FW・mDNS 等を自動テストで回帰確認する（CI でも実行） |

## ホスト VM

```bash
nix run .#vm-e14
nix run .#vm-o25l
```

- `virtualisation.vmVariant`（`modules/nixos/vm-variant.nix`）により、同じホスト構成から QEMU VM を生成する。実機へ適用する `system.build.toplevel` は変化しない。
- VM の状態（`/home` 等）はディスクイメージに保存され、再起動後も残る。初期状態に戻す場合はこのファイルを削除する。保存先は次の順に決まる。
  1. 環境変数 `NIX_DISK_IMAGE` が設定されていればそのパス。
  2. 本リポジトリ内（サブディレクトリを含む）で実行した場合は、リポジトリのルートの `.work/vm/<host>.qcow2`。
  3. それ以外（リポジトリ外や flake 参照での実行）は `${XDG_STATE_HOME:-~/.local/state}/nixos-config/vm/<host>.qcow2`。
- `/nix/store` はホストと共有するため、VM のビルドは実機用ビルドとほぼ同じ取得・ビルドで済む。
- 主ユーザ `user` で GNOME とシリアルコンソールに自動ログインする。リポジトリにパスワードを置かないため、VM に限り wheel の `sudo` をパスワード不要にしている。
- ゲストの 22 番ポートをホストの `127.0.0.1:2222` へ転送する。オンデマンド sshd は VM 内で `sudo systemctl start sshd` を実行してから、`ssh -p 2222 user@127.0.0.1` で接続する（認証は `modules/nixos/ssh.nix` の公開鍵）。
- KVM が使えない環境でも起動するが（TCG）、GNOME の表示まで数分かかる。
- 引数は QEMU の起動スクリプトへそのまま渡る。メモリ・CPU 数等の既定値は `vm-variant.nix` の `virtualisation.*` で定めている。環境変数 `QEMU_OPTS` で QEMU のオプションを追加できる。

### VM で再現しないもの

ハードウェア依存の次の項目は VM では打ち消され、実機でのみ確認できる。

- Secure Boot（Lanzaboote）と TPM2 による LUKS 自動解除: VM はブートローダを経由せずカーネルを直接起動し、LUKS ボリュームも存在しない。手順は [セットアップ・復旧手順](setup.md) を参照する。
- NVIDIA ドライバ: qemu-vm モジュールが `modesetting` に置き換える。
- データ用ディスク（o25l の scratch・archive）: `crypttab` を無効化している。
- 指紋認証・VR 機器等の実デバイス。

## ユーザ環境コンテナ

```bash
nix build .#container-home
./result | docker load
docker run --rm -it nixos-config-home:latest
```

- `pkgs.dockerTools.streamLayeredImage` で固定済みの nixpkgs から組み立てる。ベースイメージは取得しない。定義は `container/image.nix`・`container/home.nix`。
- 起動時に一般ユーザ（uid 1000 の `user`）として Home Manager の activation を実行し、そのまま `bash -l` を起動する。activation は初回起動時のみ実行される（`docker start` で再利用したコンテナでは省略される）。
- エントリポイントは root で起動し、`/nix/store` の所有者を調整した後に uid 1000 へ切り替える。`docker run --user` による uid 指定は想定していない。
- `home/user.nix` の差分を確かめる場合は、コミット前でも `git add` 後に再ビルドすればよい。

### コンテナで再現しないもの

- `stacks.*`（GUI アプリ群）は無効化している。GUI と vendor 配布物の確認はホスト VM で行う。
- GNOME の `dconf` 設定は D-Bus セッションが無いため書き込まない。
- NixOS 側の設定（`/etc/nixos-config-rev`、systemd ユニット、`/etc/codex/config.toml` 等）は含まない。プロンプトの `[sys:…]` も表示されない。
