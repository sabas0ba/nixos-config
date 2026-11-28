{ pkgs, ... }:
let
  # 導入中の ibus-engines.mozc と同一バージョンの config.proto を用いて
  # バイナリ設定ファイル（config1.db）をビルド時に生成する。
  mozcConfigDb =
    pkgs.runCommand "mozc-config1.db"
      {
        nativeBuildInputs = [ pkgs.protobuf ];
      }
      ''
        protoc -I"${pkgs.ibus-engines.mozc.src}/src" \
          --encode=mozc.config.Config \
          protocol/config.proto < ${./config.textproto} > "$out"
      '';
in
{
  xdg.configFile."mozc/config1.db".source = mozcConfigDb;
}
