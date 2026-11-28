{ pkgs, lib, ... }:
{
  boot = {
    # TPM2 による LUKS 自動解除には systemd ベースの initrd が必要である。
    initrd.systemd.enable = true;

    # Lanzaboote が systemd-boot の代わりに署名済み UKI を生成する。
    loader.systemd-boot.enable = lib.mkForce false;

    lanzaboote = {
      enable = true;
      pkiBundle = "/var/lib/sbctl";
    };
  };

  # Secure Boot 鍵の生成・登録・検証に使用する。
  environment.systemPackages = with pkgs; [ sbctl ];
}
