# 実ホスト構成を QEMU VM として起動するための差分（`nix run .#vm-<host>`）。
#
# virtualisation.vmVariant は system.build.vm にのみ適用され、実機へ適用される
# system.build.toplevel には影響しない。ここでは VM で再現できない、または VM の
# 起動を妨げるハードウェア依存の設定だけを打ち消し、それ以外はホスト構成のまま残す。
#
# qemu-vm モジュール自身が上書きするため、ここでは扱わないもの:
#   - fileSystems・swapDevices（VM 用ディスクと /nix/store の共有に置き換わる）
#   - boot.initrd.luks.devices（LUKS / TPM2 自動解除の対象が存在しない）
#   - services.xserver.videoDrivers（modesetting に置き換わり NVIDIA は無効になる）
{ lib, ... }:
let
  # qemu-vm モジュールと同じ優先度（mkForce より強い）で上書きする。
  mkVMOverride = lib.mkOverride 10;
in
{
  virtualisation.vmVariant = {
    # 既定の VM はブートローダを経由せずカーネルを直接起動するため、署名済み UKI を
    # 生成する Lanzaboote は不要である。Lanzaboote はバイナリキャッシュに無く Rust の
    # ソースビルドとなるため、無効化して VM の構築を軽くする。Secure Boot 自体の検証は
    # VM の対象外とする（docs/vm.md）。
    boot = {
      lanzaboote.enable = mkVMOverride false;
      # secureboot.nix の mkForce false を打ち消し、GRUB への切替を防ぐ。
      loader.systemd-boot.enable = mkVMOverride true;
    };

    # データ用ディスク（o25l の scratch・archive）は VM に存在しない。crypttab を残すと
    # 起動ごとに解除待ちのタイムアウトが発生する。
    environment.etc.crypttab.enable = mkVMOverride false;

    # パスワードをリポジトリに置かないため、VM ではログイン操作を省略する。
    # 主ユーザに GNOME とシリアルコンソールで自動ログインする。
    # 初回起動ウィザード（gnome-initial-setup）はデスクトップ確認や自動撮影を遮るため抑止する。
    services = {
      displayManager.autoLogin = {
        enable = true;
        user = "user";
      };
      getty.autologinUser = "user";
      gnome.gnome-initial-setup.enable = mkVMOverride false;
    };

    # vm-screenshot 等の自動検証ツールが SHARED_DIR に vm-hook を置いた場合のみ実行する。
    # 通常の対話起動（nix run .#vm-<host>）ではファイルが存在しないためスキップされる。
    systemd.services.vm-shared-hook = {
      description = "Run optional VM automation hook from /tmp/shared";
      wantedBy = [ "multi-user.target" ];
      after = [ "multi-user.target" ];
      unitConfig.ConditionPathIsExecutable = "/tmp/shared/vm-hook";
      path = [ "/run/current-system/sw" ];
      serviceConfig = {
        Type = "simple";
        User = "user";
        ExecStart = "/tmp/shared/vm-hook";
      };
    };
    # 同じ理由で VM の主ユーザにはパスワードが無く sudo を使えない。オンデマンド sshd の
    # 起動（`sudo systemctl start sshd`）等を VM 内で確かめられるよう、wheel の sudo を
    # パスワード不要にする。使い捨ての VM に限った設定である。
    security.sudo.wheelNeedsPassword = mkVMOverride false;

    virtualisation = {
      memorySize = lib.mkDefault 4096;
      cores = lib.mkDefault 4;
      # 状態（/home 等）を保持するディスク。/nix/store はホストと共有するため小さくてよい。
      diskSize = lib.mkDefault 8192;

      # オンデマンド sshd の確認用。ホストの loopback にのみ公開する。
      forwardPorts = [
        {
          from = "host";
          host = {
            address = "127.0.0.1";
            port = 2222;
          };
          guest.port = 22;
        }
      ];
    };
  };
}
