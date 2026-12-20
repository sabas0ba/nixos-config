# Microarray MAFP8800（SPI 接続: ACPI HID MAFP8800）対応を追加した libfprint。
#
# 固定済み nixpkgs（nixos-26.05）の libfprint 1.94.10 は GPD MicroPC 2 搭載の
# MAFP8800 指紋センサに未対応のため、upstream Merge Request !580 のドライバ実装
# （固定コミット SHA・SHA256 hash 指定）を 1.94.10 へ組み込んでビルドする。
#
# 参照元（公開後 7 日以上経過、境界外読み取り修正コミットを含む）:
#   https://gitlab.freedesktop.org/libfprint/libfprint/-/merge_requests/580
#   commit: 22531310390fb51e988d06638845f152f8989b78 (2026-07-16)
#
# 注意:
#   - upstream 未マージのドライバのため、将来 nixpkgs 標準の libfprint に取り込まれた
#     タイミングで本パッケージを削除し標準 fprintd へ戻す。
#   - ビルド時に生成される 70-libfprint-2.rules に acpi:MAFP8800: の spidev バインド
#     ルールが含まれるため、ホスト側で services.udev.packages にも本パッケージを追加する。
{
  fetchurl,
  libfprint,
}:
let
  mafp8800Driver = fetchurl {
    url = "https://gitlab.freedesktop.org/libfprint/libfprint/-/raw/22531310390fb51e988d06638845f152f8989b78/libfprint/drivers/mafp8800.c";
    hash = "sha256-IAzSQydeRA2l0ptEM9A384a7ME1Dde+yGq2BzQ7/T8s=";
  };
in
libfprint.overrideAttrs (old: {
  pname = "libfprint-mafp8800";

  postPatch = (old.postPatch or "") + ''
        cp ${mafp8800Driver} libfprint/drivers/mafp8800.c

        substituteInPlace meson.build \
          --replace-fail "spi_drivers = [
        'elanspi'
    ]" "spi_drivers = [
        'elanspi',
        'mafp8800',
    ]"

        substituteInPlace libfprint/meson.build \
          --replace-fail "'elanspi' :
            [ 'drivers/elanspi.c' ]," "'elanspi' :
            [ 'drivers/elanspi.c' ],
        'mafp8800' :
            [ 'drivers/mafp8800.c' ],"
  '';
})
