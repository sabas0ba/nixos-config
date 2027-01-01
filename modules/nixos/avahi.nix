# 自宅 LAN 固定のデスクトップホスト向け mDNS / DNS-SD（Avahi）。
#
# UDP 5353 を常時開放し、ホスト名・サービス（WiVRn 等）を同一 LAN へ広報する。
# 公衆 Wi-Fi や社外 LAN へ接続し得るラップトップ（gmp2）やヘッドレス機・GCE には導入しない。
{ lib, ... }:
{
  services.avahi = {
    enable = true;
    nssmdns4 = lib.mkDefault true;
    openFirewall = lib.mkDefault true;
    publish = {
      enable = lib.mkDefault true;
      addresses = lib.mkDefault true;
    };
  };
}
