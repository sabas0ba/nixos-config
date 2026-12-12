# coding agent および開発ツールの telemetry・データ収集を無効化する環境変数。
#
# 本ファイルが単一情報源であり、次の経路から参照する。
#   - modules/nixos/telemetry.nix      environment.sessionVariables（pam_env、全ユーザ・GUI・systemd --user）
#   - modules/home/agents/default.nix  home.sessionVariables および ~/.claude/settings.json
#   - modules/nixos/base.nix           /etc/codex/config.toml ([shell_environment_policy.set])
#   - flake.nix                        devShells.bootstrap の環境変数
#
# sabas0ba/dotfiles の nix/telemetry.nix を基に本リポジトリで独立管理する。
{
  # --- Claude Code ------------------------------------------------------------
  # https://code.claude.com/docs/en/data-usage#telemetry-services

  # 利用状況の metrics。Remote Control が依存する feature flag の評価も無効化する。
  DISABLE_TELEMETRY = "1";

  # 内部エラーの stack trace 等を外部のエラー追跡サービスへ送る機能。
  DISABLE_ERROR_REPORTING = "1";

  # /feedback、/bug、/share による会話履歴の送信。
  DISABLE_FEEDBACK_COMMAND = "1";

  # セッション品質の survey と、その後の transcript 共有の確認。
  CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY = "1";

  # 非必須通信の一括停止（自動更新、release notes、可用性確認等）。
  # 環境は Nix で固定しているため自動更新の停止は許容する。
  CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC = "1";

  # --- GitHub CLI -------------------------------------------------------------
  # gh 2.91.0 以降の利用状況 telemetry。false 相当の値で無効化する。
  GH_TELEMETRY = "false";

  # --- GitHub Copilot CLI -----------------------------------------------------
  # Copilot CLI は使用しない前提で offline mode とし、telemetry 送信を抑止する。
  COPILOT_OFFLINE = "true";

  # --- Orca（stablyai/orca） -------------------------------------------------
  # https://github.com/stablyai/orca/blob/v1.4.290/docs/site/content/docs/telemetry.mdx
  # DO_NOT_TRACK と同じ扱いの Orca 固有の停止スイッチ。診断 bundle の upload も止まる。
  ORCA_TELEMETRY_DISABLED = "1";

  # --- 共通 -------------------------------------------------------------------
  # 個別指定が無いツールに対する補完的な opt-out 慣習。
  DO_NOT_TRACK = "1";
}
