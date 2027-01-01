# ヘッドレス NixOS VM による E2E テスト（pkgs.testers.runNixOSTest）。
#
# 実機向け GUI・NVIDIA・Secure Boot を除外した server / client の 2 VM を起動し、
# modules/nixos/base.nix・ssh.nix・tailscale.nix および Home Manager（cli.nix・agents）の
# 実行時挙動（オンデマンド sshd + iptables 連動・firewall リロード耐性・Tailscale 露出最小設定・
# Avahi mDNS・Starship プロンプト・権限境界・telemetry 設定）を検証する。
{
  pkgs,
  home-manager,
}:
pkgs.testers.runNixOSTest {
  name = "nixos-config-e2e";

  # ハング時に長時間待機しないようテスト全体のタイムアウトを 3 分に制限する。
  globalTimeout = 180;

  # base.nix が nixpkgs.config.allowUnfree を設定するため、テスト側の pkgs 固定を解除する。
  node.pkgsReadOnly = false;

  nodes = {
    server = {
      imports = [
        ../modules/nixos/base.nix
        ../modules/nixos/ssh.nix
        ../modules/nixos/tailscale.nix
        home-manager.nixosModules.home-manager
      ];

      networking.hostName = "server";
      environment.etc."nixos-config-rev".text = "e2etest";

      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        users.user = {
          imports = [
            ../modules/home/cli.nix
            ../modules/home/agents
          ];
          home.stateVersion = "26.05";
        };
      };

      system.stateVersion = "26.05";
    };

    client = {
      networking.hostName = "client";
      environment.systemPackages = with pkgs; [
        netcat
        openssh
      ];
      system.stateVersion = "26.05";
    };
  };

  testScript = ''
    import json

    start_all()
    server.wait_for_unit("multi-user.target")
    server.wait_for_unit("firewall.service")
    server.wait_for_unit("home-manager-user.service")
    client.wait_for_unit("multi-user.target")

    # --- 1. 起動直後: sshd 停止・Avahi 無効・TCP 22 はファイアウォールで遮断 ---
    server.fail("systemctl is-active --quiet sshd.service")
    server.fail("systemctl is-active --quiet sshd-firewall.service")
    server.fail("systemctl is-active --quiet avahi-daemon.service")

    fw_v4_closed = server.succeed("iptables -L nixos-fw-sshd -n")
    fw_v6_closed = server.succeed("ip6tables -L nixos-fw-sshd -n")
    assert "dpt:22" not in fw_v4_closed, f"unexpected IPv4 port 22 rule while stopped: {fw_v4_closed}"
    assert "dpt:22" not in fw_v6_closed, f"unexpected IPv6 port 22 rule while stopped: {fw_v6_closed}"

    # 停止中はクライアントからの TCP 22 接続が遮断される。
    client.fail("nc -z -w 2 server 22")

    # テスト用の一時 SSH 鍵をランタイム生成して user へ配置（秘密鍵をリポジトリに置かない）。
    client.succeed("ssh-keygen -t ecdsa -b 384 -N \"\" -C e2e-client -f /tmp/e2e_key")
    client.succeed("ssh-keygen -t ed25519 -N \"\" -C e2e-weak -f /tmp/e2e_weak_key")
    pubkey = client.succeed("cat /tmp/e2e_key.pub").strip()
    weak_pubkey = client.succeed("cat /tmp/e2e_weak_key.pub").strip()
    server.succeed(
        "install -d -m 700 -o user -g users /home/user/.ssh",
        f"printf '%s\\n%s\\n' '{pubkey}' '{weak_pubkey}' > /home/user/.ssh/authorized_keys",
        "chown user:users /home/user/.ssh/authorized_keys",
        "chmod 600 /home/user/.ssh/authorized_keys",
    )

    # 宣言済みのホスト公開鍵に非推奨の ssh-ed25519 が含まれていないこと。
    server.succeed("test ! -f /etc/ssh/authorized_keys.d/user || ! grep -q ssh-ed25519 /etc/ssh/authorized_keys.d/user")

    # --- 2. オンデマンド sshd 起動: ファイアウォール連動・tailscale0 除外・公開鍵認証のみ許可 ---
    server.succeed("systemctl start sshd.service")
    server.wait_for_unit("sshd.service")
    server.wait_for_unit("sshd-firewall.service")

    fw_v4_open = server.succeed("iptables -S nixos-fw-sshd")
    fw_v6_open = server.succeed("ip6tables -S nixos-fw-sshd")
    assert "-i tailscale0 -j RETURN" in fw_v4_open, f"missing tailscale0 exclude in IPv4: {fw_v4_open}"
    assert "-i tailscale0 -j RETURN" in fw_v6_open, f"missing tailscale0 exclude in IPv6: {fw_v6_open}"
    assert "--dport 22 -j ACCEPT" in fw_v4_open, f"missing IPv4 port 22 rule while active: {fw_v4_open}"
    assert "--dport 22 -j ACCEPT" in fw_v6_open, f"missing IPv6 port 22 rule while active: {fw_v6_open}"

    # NixOS テストドライバの backdoor shell の標準入力を ssh が奪ってデッドロックしないよう
    # 必ず -n（stdin を /dev/null へ接続）と BatchMode=yes を指定し、各コマンドに timeout を掛ける。
    ssh_opts = "-n -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5"
    whoami = client.succeed(f"ssh {ssh_opts} -i /tmp/e2e_key user@server whoami", timeout=30).strip()
    assert whoami == "user", f"unexpected ssh user: {whoami}"

    # 非推奨の Ed25519 鍵は authorized_keys にあっても sshd が拒否すること。
    client.fail(
        f"ssh {ssh_opts} -i /tmp/e2e_weak_key -o IdentitiesOnly=yes user@server true",
        timeout=30,
    )

    # パスワード認証は無効化されていること。
    client.fail(
        f"ssh {ssh_opts} -o PubkeyAuthentication=no "
        "-o PreferredAuthentications=password user@server true",
        timeout=30,
    )

    # Starship プロンプトが警告ゼロで描画され、[SSHD:ON] と [sys:e2etest] を含むこと。
    prompt_on = server.succeed(
        "su - user -c 'TERM=xterm-256color starship prompt 2>&1' </dev/null",
        timeout=30,
    )
    assert "[WARN]" not in prompt_on and "[ERROR]" not in prompt_on, f"starship warning: {prompt_on}"
    assert "[SSHD:ON]" in prompt_on, f"missing SSHD:ON indicator: {prompt_on}"
    assert "[sys:e2etest]" in prompt_on, f"missing sys rev indicator: {prompt_on}"

    # --- 3. firewall 再読込後も sshd 稼働中なら TCP 22 許可と tailscale0 除外を維持 ---
    server.succeed("systemctl reload firewall.service", timeout=30)
    fw_v4_reloaded = server.succeed("iptables -S nixos-fw-sshd", timeout=15)
    assert "-i tailscale0 -j RETURN" in fw_v4_reloaded, f"tailscale0 exclude lost after reload: {fw_v4_reloaded}"
    assert "--dport 22 -j ACCEPT" in fw_v4_reloaded, f"port 22 rule lost after firewall reload: {fw_v4_reloaded}"
    client.succeed(f"ssh {ssh_opts} -i /tmp/e2e_key user@server true", timeout=30)

    # --- 5. sshd 停止: ファイアウォール自動閉鎖・[SSHD:ON] 消去 ---
    server.succeed("systemctl stop sshd.service", timeout=30)
    server.wait_until_fails("systemctl is-active --quiet sshd-firewall.service", timeout=15)

    fw_v4_restopped = server.succeed("iptables -L nixos-fw-sshd -n", timeout=15)
    fw_v6_restopped = server.succeed("ip6tables -L nixos-fw-sshd -n", timeout=15)
    assert "dpt:22" not in fw_v4_restopped, f"stale IPv4 port 22 rule after stop: {fw_v4_restopped}"
    assert "dpt:22" not in fw_v6_restopped, f"stale IPv6 port 22 rule after stop: {fw_v6_restopped}"
    client.fail("nc -z -w 2 server 22", timeout=15)

    prompt_off = server.succeed(
        "su - user -c 'TERM=xterm-256color starship prompt 2>&1' </dev/null",
        timeout=30,
    )
    assert "[SSHD:ON]" not in prompt_off, f"stale SSHD:ON indicator after stop: {prompt_off}"
    assert "[sys:e2etest]" in prompt_off

    # --- 6. 権限境界・timer・telemetry・共通設定の確認 ---
    groups = server.succeed("id -Gn user").split()
    assert "docker" not in groups, f"unexpected docker group: {groups}"
    assert "libvirtd" not in groups, f"unexpected libvirtd group: {groups}"
    server.succeed("systemctl is-enabled nix-gc.timer")

    codex_cfg = server.succeed("cat /etc/codex/config.toml")
    assert 'cli_auth_credentials_store = "keyring"' in codex_cfg
    assert 'DISABLE_TELEMETRY = "1"' in codex_cfg

    # home-manager を適用しない root でも pam_env / set-environment 経由で設定されること。
    pam_env = server.succeed("cat /etc/pam/environment")
    assert "DO_NOT_TRACK" in pam_env, f"DO_NOT_TRACK missing in pam env: {pam_env}"
    root_dnt = server.succeed("bash -lc 'echo $DO_NOT_TRACK'").strip()
    assert root_dnt == "1", f"unexpected DO_NOT_TRACK for root: {root_dnt!r}"

    vscode_policy = json.loads(server.succeed("cat /etc/vscode/policy.json"))
    assert vscode_policy["TelemetryLevel"] == "off", f"unexpected VS Code policy: {vscode_policy}"
    chrome_policy = json.loads(server.succeed("cat /etc/opt/chrome/policies/managed/extra.json"))
    assert chrome_policy["MetricsReportingEnabled"] is False, f"unexpected Chrome policy: {chrome_policy}"

    # Orca は symlink・root 以外の所有・group/world 書き込み可を不正とみなし起動を止める。
    orca_policy_path = "/etc/orca/managed-policy.json"
    server.succeed(f"test -f {orca_policy_path} && test ! -L {orca_policy_path}")
    orca_policy_stat = server.succeed(f"stat -c '%u %a' {orca_policy_path}").strip()
    assert orca_policy_stat == "0 644", f"unexpected Orca policy owner/mode: {orca_policy_stat}"
    orca_policy = json.loads(server.succeed(f"cat {orca_policy_path}"))
    assert orca_policy == {"disableTelemetry": True}, f"unexpected Orca policy: {orca_policy}"

    # --- 7. Tailscale クライアントの露出最小・非転送・ログ抑止設定の確認 ---
    server.wait_for_unit("tailscaled.service")
    # tailscaled-set.service は RemainAfterExit なしの Type=oneshot のため Result=success で確認する。
    ts_set_result = server.succeed("systemctl show -P Result tailscaled-set.service").strip()
    assert ts_set_result == "success", f"tailscaled-set.service did not succeed: {ts_set_result}"

    fw_v4_all = server.succeed("iptables -L nixos-fw -v -n")
    fw_v6_all = server.succeed("ip6tables -L nixos-fw -v -n")
    assert "41641" not in fw_v4_all, f"unexpected IPv4 UDP 41641 open rule: {fw_v4_all}"
    assert "41641" not in fw_v6_all, f"unexpected IPv6 UDP 41641 open rule: {fw_v6_all}"
    assert "tailscale0" not in fw_v4_all, f"tailscale0 must not be in trustedInterfaces: {fw_v4_all}"
    assert "tailscale0" not in fw_v6_all, f"tailscale0 must not be in trustedInterfaces: {fw_v6_all}"

    assert server.succeed("sysctl -n net.ipv4.conf.all.forwarding").strip() == "0"
    assert server.succeed("sysctl -n net.ipv6.conf.all.forwarding").strip() == "0"

    ts_env = server.succeed("systemctl show -p Environment tailscaled.service")
    assert "TS_DISABLE_TAILDROP=true" in ts_env, f"Taildrop not disabled: {ts_env}"
    assert "TS_NO_LOGS_NO_SUPPORT=true" in ts_env, f"Upstream logging not disabled: {ts_env}"

    ts_prefs = json.loads(server.succeed("tailscale debug prefs"))
    assert ts_prefs.get("RouteAll") is False, f"expected RouteAll=False: {ts_prefs}"
    assert ts_prefs.get("RunSSH") is False, f"expected RunSSH=False: {ts_prefs}"

    nm_conf = server.succeed("cat /etc/NetworkManager/NetworkManager.conf")
    assert "interface-name:tailscale0" in nm_conf, f"tailscale0 missing from NetworkManager unmanaged: {nm_conf}"
  '';
}
