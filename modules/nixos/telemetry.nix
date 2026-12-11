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
_:
let
  telemetry = import ../common/telemetry.nix;
in
{
  environment = {
    sessionVariables = telemetry;

    # VS Code 1.106 以降が読む Linux 向けポリシーファイル。
    # https://code.visualstudio.com/docs/enterprise/policies
    # 拡張機能の telemetry は本設定の対象外であり、拡張ごとの設定に従う。
    etc."vscode/policy.json".text = builtins.toJSON {
      # 利用状況・エラー・クラッシュレポートの送信をすべて止める。
      TelemetryLevel = "off";
      # issue reporter、survey 等の feedback 機能。
      EnableFeedback = false;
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
}
