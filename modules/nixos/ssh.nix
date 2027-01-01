# オンデマンド SSH サーバ（公開鍵認証専用・通常停止・ファイアウォール連動）。
#
# ホスト間通信の入口を SSH 1 本に集約する。不要時は sshd を自動起動せず、
# ファイアウォールの TCP 22 許可も閉じたままとする。接続を受ける側でのみ
# `sudo systemctl start sshd` を実行すると sshd-firewall.service が連動して
# ポートを開放し、`sudo systemctl stop sshd`・プロセス終了・再起動で再び閉じる。
#
# Tailscale が有効なホストでは、既定で tailscale0 からの SSH 着信を拒否する（外向き専用）。
# GCE 等で Tailscale 経由に限定する場合は `ssh.firewallInterfaces = [ "tailscale0" ];` を指定する。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.ssh;
  sshPolicy = import ../common/ssh-policy.nix;
  sshKeys = import ../common/ssh-keys.nix;
  sshPorts = config.services.openssh.ports;
  iptables = "${pkgs.iptables}/bin/iptables";
  ip6tables = "${pkgs.iptables}/bin/ip6tables";
  systemctl = "${pkgs.systemd}/bin/systemctl";

  openPortRules =
    cmd:
    let
      excludeRules = map (
        iface: "${cmd} -w -A nixos-fw-sshd -i ${lib.escapeShellArg iface} -j RETURN"
      ) cfg.firewallExcludeInterfaces;
      acceptRules =
        if cfg.firewallInterfaces != [ ] then
          lib.concatMap (
            iface:
            map (
              port:
              "${cmd} -w -A nixos-fw-sshd -i ${lib.escapeShellArg iface} -p tcp --dport ${toString port} -j ACCEPT"
            ) sshPorts
          ) cfg.firewallInterfaces
        else
          map (port: "${cmd} -w -A nixos-fw-sshd -p tcp --dport ${toString port} -j ACCEPT") sshPorts;
    in
    lib.concatStringsSep "\n" (excludeRules ++ acceptRules);

  openSshFirewall = pkgs.writeShellScript "sshd-firewall-open" ''
    set -euo pipefail
    for cmd in ${iptables} ${ip6tables}; do
      if "$cmd" -w -L nixos-fw-sshd >/dev/null 2>&1; then
        "$cmd" -w -F nixos-fw-sshd
        ${openPortRules ''"$cmd"''}
      fi
    done
  '';

  closeSshFirewall = pkgs.writeShellScript "sshd-firewall-close" ''
    set -euo pipefail
    for cmd in ${iptables} ${ip6tables}; do
      if "$cmd" -w -L nixos-fw-sshd >/dev/null 2>&1; then
        "$cmd" -w -F nixos-fw-sshd
      fi
    done
  '';
in
{
  options.ssh = {
    firewallInterfaces = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = ''
        SSH ポートを許可するインタフェースの許可リスト。
        空の場合は firewallExcludeInterfaces を除く全インタフェースで許可する。
      '';
    };

    firewallExcludeInterfaces = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = lib.optionals (config.services.tailscale.enable && cfg.firewallInterfaces == [ ]) [
        config.services.tailscale.interfaceName
      ];
      description = ''
        SSH ポートの動的開放から除外するインタフェース。
        Tailscale が有効かつ firewallInterfaces が空のホストでは既定で tailscale0 を除外し、
        Tailnet 外部からの着信を遮断する。
      '';
    };
  };

  config = {
    assertions = [
      {
        assertion = !config.networking.firewall.enable || !config.networking.nftables.enable;
        message = "modules/nixos/ssh.nix の動的ファイアウォール制御は iptables バックエンドを前提としている。";
      }
      {
        assertion = !(cfg.firewallInterfaces != [ ] && cfg.firewallExcludeInterfaces != [ ]);
        message = "ssh.firewallInterfaces と ssh.firewallExcludeInterfaces は同時に指定できない。";
      }
      {
        assertion = builtins.all sshPolicy.isAllowedPublicKey sshKeys;
        message = "modules/common/ssh-keys.nix に許可外の公開鍵が含まれている（ecdsa-sha2-nistp384 / ecdsa-sha2-nistp521 のみ許可）。";
      }
    ];

    services.openssh = {
      enable = true;
      # 停止中もポート 22 を開けっぱなしにしないため、静的開放は無効化する。
      openFirewall = false;
      startWhenNeeded = false;
      # ホスト鍵は ECDSA P-384 のみに限定し、Ed25519・RSA を生成しない。
      hostKeys = lib.mkDefault [ sshPolicy.hostKey ];
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
        X11Forwarding = false;
        AllowAgentForwarding = false;
        PubkeyAcceptedAlgorithms = lib.concatStringsSep "," sshPolicy.pubkeyAcceptedAlgorithms;
        HostKeyAlgorithms = lib.concatStringsSep "," sshPolicy.hostKeyAlgorithms;
        KexAlgorithms = sshPolicy.kexAlgorithms;
      };
    };

    # ファイアウォール再読込時も sshd の稼働状態に合わせて専用チェーンを再構築する。
    # nixos-fw-accept ではなく組み込みの ACCEPT を使うことで、firewall-start 側の
    # nixos-fw-accept 削除と参照カウントが競合しないようにする。
    networking.firewall = lib.mkIf config.networking.firewall.enable {
      extraCommands = ''
        ip46tables -N nixos-fw-sshd 2>/dev/null || true
        ip46tables -F nixos-fw-sshd
        if ${systemctl} is-active --quiet sshd.service; then
          ${openPortRules "ip46tables"}
        fi
        ip46tables -A nixos-fw -j nixos-fw-sshd
      '';
      extraStopCommands = ''
        ip46tables -F nixos-fw-sshd 2>/dev/null || true
        ip46tables -X nixos-fw-sshd 2>/dev/null || true
      '';
    };

    systemd.services = {
      # 起動時の自動待ち受けを無効化し、明示的な `systemctl start sshd` 時のみ稼働させる。
      sshd.wantedBy = lib.mkForce [ ];

      # sshd.service のライフサイクルに連動して TCP 22 の許可を開閉する。
      sshd-firewall = lib.mkIf config.networking.firewall.enable {
        description = "Open firewall ports while sshd is active";
        after = [
          "firewall.service"
          "sshd.service"
        ];
        bindsTo = [ "sshd.service" ];
        partOf = [ "sshd.service" ];
        wantedBy = [ "sshd.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = openSshFirewall;
          ExecStop = closeSshFirewall;
        };
      };
    };

    # 鍵の一覧は modules/common/ssh-keys.nix。
    users.users.user.openssh.authorizedKeys.keys = sshKeys;
  };
}
