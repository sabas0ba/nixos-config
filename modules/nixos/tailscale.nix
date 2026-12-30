# Tailscale クライアント（露出最小・外向き接続専用を既定とする）。
#
# - ローカル LAN / Wi-Fi 側へ待ち受けポート（UDP 41641 を含む）を開放せず（openFirewall = false）、
#   外向き UDP NAT traversal および DERP 中継のみで接続を確立する。
# - networking.firewall.trustedInterfaces に tailscale0 を追加しないため、
#   Tailnet 内の他ノードから開始される着信接続もホスト側ファイアウォールで遮断する。
# - ローカルネットワークを Tailnet へ引き込まないよう IP forwarding / Subnet Router / Exit Node
#   （useRoutingFeatures = "none"）および他ノード広報経路の受信（--accept-routes=false）を無効化する。
# - Tailscale SSH サーバ（--ssh=false）、Taildrop、upstream への継続ログ送信
#   （TS_NO_LOGS_NO_SUPPORT=true）を既定で無効化する。
{
  config,
  lib,
  ...
}:
let
  cfg = config.services.tailscale;
in
{
  services.tailscale = {
    enable = lib.mkDefault true;
    openFirewall = lib.mkDefault false;
    useRoutingFeatures = lib.mkDefault "none";
    disableTaildrop = lib.mkDefault true;
    disableUpstreamLogging = lib.mkDefault true;
    extraSetFlags = lib.mkDefault [
      "--accept-routes=false"
      "--ssh=false"
    ];
  };

  # NetworkManager が tailscale0 を管理対象としてプローブ・待機しないよう除外する。
  networking.networkmanager.unmanaged = lib.mkIf config.networking.networkmanager.enable [
    "interface-name:${cfg.interfaceName}"
  ];
}
