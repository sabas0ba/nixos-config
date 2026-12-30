# GNOME デスクトップ環境の VM E2E テストとスクリーンショット出力（pkgs.testers.runNixOSTest）。
#
# modules/nixos/base.nix・desktop/gnome.nix・japanese.nix および home/user.nix を適用した
# VM を起動し、GNOME Shell・拡張機能（dash-to-dock・system-monitor・tiling-assistant）・
# dconf 設定の反映を検証したうえで、デスクトップ画面を $out/desktop.png に保存する。
{
  pkgs,
  home-manager,
}:
pkgs.testers.runNixOSTest {
  name = "nixos-config-desktop-e2e";

  globalTimeout = 300;
  node.pkgsReadOnly = false;

  nodes.desktop = {
    imports = [
      ../modules/nixos/base.nix
      ../modules/nixos/desktop/gnome.nix
      ../modules/nixos/japanese.nix
      home-manager.nixosModules.home-manager
    ];

    networking.hostName = "desktop-e2e";
    environment.etc."nixos-config-rev".text = "desktop-e2e";

    services = {
      displayManager.autoLogin = {
        enable = true;
        user = "user";
      };
      gnome.gnome-initial-setup.enable = false;
    };

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
      backupFileExtension = "backup";
      users.user = {
        imports = [
          ../home/user.nix
          (
            { lib, options, ... }:
            {
              # 大型 GUI アプリのスタックは除外し、GNOME 本体・拡張・dconf・IME のみを検証対象とする。
              stacks = lib.mapAttrs (_: _: { enable = lib.mkForce false; }) options.stacks;
            }
          )
        ];
      };
    };

    virtualisation = {
      memorySize = 4096;
      cores = 4;
      qemu.options = [
        "-vga none"
        "-device virtio-vga,xres=1280,yres=800"
      ];
    };

    system.stateVersion = "26.05";
  };

  testScript = ''
    import time

    user_env = "LC_ALL=C XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"

    def run_user(cmd: str) -> str:
        return desktop.succeed(f"su - user -c '{user_env} {cmd}' </dev/null", timeout=30)

    start_all()
    desktop.wait_for_unit("graphical.target")
    desktop.wait_for_unit("home-manager-user.service")

    # セッション D-Bus ソケットと gnome-shell プロセスの起動を待つ（su の試行回数を抑える）。
    desktop.wait_until_succeeds(
        "test -S /run/user/1000/bus && pgrep -u user -f gnome-shell >/dev/null",
        timeout=120,
    )

    expected_extensions = [
        "dash-to-dock@micxgx.gmail.com",
        "system-monitor@gnome-shell-extensions.gcampax.github.com",
        "tiling-assistant@leleat-on-github",
    ]
    for ext in expected_extensions:
        desktop.wait_until_succeeds(
            f"su - user -c '{user_env} gnome-extensions info {ext}' </dev/null | grep -Eq 'State: (ACTIVE|ENABLED)'",
            timeout=60,
        )

    # system-monitor の表示項目（CPU・メモリのみ有効、スワップ・通信量は無効）を確認する。
    # 拡張スキーマは各拡張の schemas/ 配下に置かれるため、dconf データベースの実値を直接検査する。
    dconf_prefix = "/org/gnome/shell/extensions/system-monitor"
    assert run_user(f"dconf read {dconf_prefix}/show-cpu").strip() == "true"
    assert run_user(f"dconf read {dconf_prefix}/show-memory").strip() == "true"
    assert run_user(f"dconf read {dconf_prefix}/show-swap").strip() == "false"
    assert run_user(f"dconf read {dconf_prefix}/show-upload").strip() == "false"
    assert run_user(f"dconf read {dconf_prefix}/show-download").strip() == "false"

    # 入力ソース（mozc-on）が設定されていることを確認する。
    sources = run_user("gsettings get org.gnome.desktop.input-sources sources").strip()
    assert "mozc-on" in sources, f"unexpected input sources: {sources}"

    # オンデマンド GNOME Remote Desktop:
    # 1. システム側（Remote Login）は停止しており、FW にポート 3389 の許可ルールがないこと。
    desktop.fail("systemctl is-active --quiet gnome-remote-desktop.service")
    fw_v4 = desktop.succeed("iptables -S")
    fw_v6 = desktop.succeed("ip6tables -S")
    assert "3389" not in fw_v4, f"unexpected IPv4 port 3389 rule: {fw_v4}"
    assert "3389" not in fw_v6, f"unexpected IPv6 port 3389 rule: {fw_v6}"

    # 2. ログイン時リセットサービスが成功しており、Desktop Sharing が無効・3389 未待ち受けであること。
    desktop.wait_until_succeeds(
        f"su - user -c '{user_env} systemctl --user show -p Result --value gnome-remote-desktop-reset.service' </dev/null | grep -qx success",
        timeout=30,
    )
    rdp_status_init = run_user("grdctl status")
    assert "Status: disabled" in rdp_status_init, f"unexpected initial grdctl status: {rdp_status_init}"
    assert run_user("dconf read /org/gnome/desktop/remote-desktop/rdp/enable").strip() == "false"
    listening = desktop.succeed("ss -tln")
    assert ":3389" not in listening, f"unexpected TCP 3389 listener: {listening}"

    # 3. grdctl rdp enable で有効化でき、reset サービスの再実行で無効へ戻ること。
    run_user("grdctl rdp enable")
    rdp_status_on = run_user("grdctl status")
    assert "Status: enabled" in rdp_status_on, f"unexpected enabled grdctl status: {rdp_status_on}"
    assert run_user("dconf read /org/gnome/desktop/remote-desktop/rdp/enable").strip() == "true"
    run_user("systemctl --user start gnome-remote-desktop-reset.service")
    rdp_status_reset = run_user("grdctl status")
    assert "Status: disabled" in rdp_status_reset, f"unexpected reset grdctl status: {rdp_status_reset}"
    assert run_user("dconf read /org/gnome/desktop/remote-desktop/rdp/enable").strip() == "false"

    # 初回ログイン時の Welcome モーダル（gnome-tour 検出時に表示）を Esc で閉じ、
    # 続けて Super キー（meta_l）で Overview を閉じて通常デスクトップ画面を撮影する。
    time.sleep(3)
    desktop.send_key("esc")
    time.sleep(1)
    desktop.send_key("meta_l")
    time.sleep(1)
    desktop.screenshot("desktop")
  '';
}
