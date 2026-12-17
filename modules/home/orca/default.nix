# Orca の初期設定。
#
# Orca は設定を `~/.config/orca/profiles/local-default/profile-state.db`（SQLite）に
# 保存し、起動中に書き換える。そのため設定ファイルを Nix で固定することはできない。
# 初回起動前に旧形式の `orca-data.json` を置くと Orca がそれを SQLite へ移行するため、
# プロファイルがまだ存在しない場合に限り、ここで生成した JSON を一度だけ配置する。
# 以降の変更は Orca 側の設定画面で行う（再配置はしない）。
#
# 移行経路は Orca の公開仕様ではない。版を上げる際は、隔離した HOME で起動して
# 値が反映されることを確認する（v1.4.290 で確認済み）。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  # v1.4.290 が認識する TUI エージェントの ID。antigravity は agy を指す。
  tuiAgents = [
    "claude"
    "claude-agent-teams"
    "codebuddy"
    "openclaude"
    "codex"
    "autohand"
    "opencode"
    "opencode2"
    "mimo-code"
    "pi"
    "omp"
    "prime-agent"
    "qoder"
    "qoder-cn"
    "antigravity"
    "aider"
    "goose"
    "amp"
    "kilo"
    "kiro"
    "crush"
    "aug"
    "cline"
    "codebuff"
    "freebuff"
    "command-code"
    "continue"
    "cursor"
    "droid"
    "kimi"
    "mistral-vibe"
    "qwen-code"
    "rovo"
    "hermes"
    "openclaw"
    "copilot"
    "grok"
    "devin"
    "ante"
    "trae"
    "muse"
    "zcode"
    "dsh"
    "reasonix"
    "jcode"
  ];
  enabledTuiAgents = [
    "claude"
    "codex"
    "antigravity"
  ];

  settings = {
    # 新規エージェントの既定をチャット UI ではなくターミナルにする。
    agentDefaultSurface = "terminal";

    # 利用状況の送信に同意しない。送信自体は環境変数と managed policy でも止めている。
    telemetry.optedIn = false;

    disabledTuiAgents = lib.subtractLists enabledTuiAgents tuiAgents;

    # 既定の full-access（承認なし実行）を使わず、各エージェント自身の設定に従わせる。
    # agentYoloDefaultsMigrated が未設定だと初回移行時に全エージェントへ YOLO 引数・
    # 環境変数が自動注入され、agentPermissionDefault = "own" のまま引数欄へ残るため、
    # 移行済みとして空の初期値を明示する。
    agentYoloDefaultsMigrated = true;
    agentDefaultArgs = { };
    agentDefaultEnv = { };
    agentLaunchChoices = { };
    agentPermissionDefault = "own";
    agentPermissionOverrides = { };
    nativeChatPermissionMode = "ask";

    # 共有、モバイル連携、bot、リモート接続、アカウント切替を使わない。
    artifactSharingEnabled = false;
    agentSkillSharingEnabled = false;
    botsEnabled = false;
    showMobileButton = false;
    experimentalMobile = false;
    browserClientHostedRemoteEnabled = false;
    experimentalSharedCodexServers = false;
    experimentalAccountSwitching = false;

    # Antigravity のサーバ部分の自動更新は cooldown を設定できないため止める。
    antigravityServerAutoUpdateEnabled = false;
  };

  orcaData = (pkgs.formats.json { }).generate "orca-data.json" {
    schemaVersion = 1;
    inherit settings;
  };

  profileDir = "${config.xdg.configHome}/orca/profiles/local-default";
in
{
  config = lib.mkIf config.stacks.dev.enable {
    home.activation.orcaInitialSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [ ! -e "${profileDir}/profile-state.db" ] && [ ! -e "${profileDir}/orca-data.json" ]; then
        run mkdir -p "${profileDir}"
        run install -m 0600 ${orcaData} "${profileDir}/orca-data.json"
      fi
    '';
  };
}
