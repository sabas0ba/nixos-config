# telemetry・データ収集の無効化を system 層で全ユーザ・全セッションへ適用する。
#
# 環境変数の一覧は modules/common/telemetry.nix を単一情報源とする。
# home.sessionVariables はシェルが hm-session-vars.sh を読み込む場合にのみ反映され、
# GNOME から起動した GUI アプリ、systemd user service、home-manager を適用しない
# ユーザ（modules/nixos/gaming.nix の専用ユーザ）には届かない。
# environment.sessionVariables は pam_env によりログイン時（GDM、SSH、TTY、
# systemd --user の PAM サービス systemd-user）に設定されるため、これらにも適用される。
#
# 環境変数を参照しないアプリは、利用者が上書きできない system 層の管理ポリシーで
# 個別に無効化する。ポリシーファイルの配置のみであり、アプリ本体は導入しない。
#
# pam_env にはユーザ単位の除外が無いため、ホスト単位で外す変数を
# telemetry.excludeVariables で指定する。
{ config, lib, ... }:
let
  telemetry = import ../common/telemetry.nix;
  cfg = config.telemetry;
in
{
  options.telemetry.excludeVariables = lib.mkOption {
    type = lib.types.listOf (lib.types.enum (builtins.attrNames telemetry));
    default = [ ];
    example = [
      "DISABLE_TELEMETRY"
      "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"
    ];
    description = ''
      environment.sessionVariables（pam_env）へ配らない telemetry 無効化変数。
      値は modules/common/telemetry.nix のキーに限る。
      Claude Code の Remote Control は feature flag の評価を要し、
      DISABLE_TELEMETRY と CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC で利用できなくなる
      （https://code.claude.com/docs/en/data-usage）。Remote Control を常用する
      ホストでは example の 2 つを指定する。
      home-manager の modules/home/agents が設定する home.sessionVariables と
      ~/.claude/settings.json の env は本 option の対象外である。
    '';
  };

  config = {
    environment = {
      sessionVariables = removeAttrs telemetry cfg.excludeVariables;

      # VS Code 1.106 以降が読む Linux 向けポリシーファイル。
      # https://code.visualstudio.com/docs/enterprise/policies
      # 拡張機能の telemetry は本設定の対象外であり、拡張ごとの設定に従う。
      etc."vscode/policy.json".text = builtins.toJSON {
        # 利用状況・エラー・クラッシュレポートの送信をすべて止める。
        TelemetryLevel = "off";
        # issue reporter、survey 等の feedback 機能。
        EnableFeedback = false;
      };

      # Orca（pkgs/orca.nix）の Linux 向け managed policy。
      # https://github.com/stablyai/orca/blob/v1.4.290/docs/site/content/docs/managed-configuration.mdx
      # Orca は symlink・root 以外の所有・group/world 書き込み可のファイルを不正とみなし、
      # fail-closed で起動を止めるため、mode を指定して /etc/static への symlink ではなく
      # 実ファイルとして配置する。disableTelemetry のみの指定ではサインインは要求されない。
      # telemetry.excludeVariables の対象外であり、常に配置する。
      etc."orca/managed-policy.json" = {
        text = builtins.toJSON { disableTelemetry = true; };
        mode = "0644";
      };
    };

    # Google Chrome の managed policy（/etc/opt/chrome/policies/managed/extra.json）。
    # programs.chromium はポリシーの配置のみを行い、ブラウザ本体は導入しない。
    # https://support.google.com/chrome/a/answer/9027408
    # https://support.google.com/chrome/a/answer/16191236
    programs.chromium = {
      enable = true;
      extraOpts = {
        # 利用統計（UMA）とクラッシュレポート。
        MetricsReportingEnabled = false;
        # URL と紐づく利用統計（UKM）。
        UrlKeyedAnonymizedDataCollectionEnabled = false;
        # フィードバックレポートの送信。
        UserFeedbackAllowed = false;
        # WebRTC のイベントログの収集。
        WebRtcEventLogCollectionAllowed = false;
        # 通信エラーの Google への報告（Domain Reliability）。
        DomainReliabilityAllowed = false;
      };
    };
  };
}
