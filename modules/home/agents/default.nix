{ pkgs, ... }:
let
  telemetry = import ../../common/telemetry.nix;
  jsonFormat = pkgs.formats.json { };
in
{
  home = {
    sessionVariables = telemetry;

    # ディレクトリ全体ではなく管理対象ファイルだけを個別に symlink する。
    # 各ディレクトリには agent 自身の履歴・状態・認証ファイルが同居するため。
    file = {
      ".claude/CLAUDE.md".source = ./claude/CLAUDE.md;
      ".claude/settings.json".source = jsonFormat.generate "claude-settings.json" {
        "$schema" = "https://json.schemastore.org/claude-code-settings.json";
        env = telemetry;
        permissions = {
          deny = [
            "Read(~/.ssh/**)"
            "Read(~/.gnupg/**)"
            "Read(~/.aws/**)"
            "Read(~/.azure/**)"
            "Read(~/.config/gcloud/**)"
            "Read(~/.config/gh/**)"
            "Read(~/.kube/**)"
            "Read(~/.docker/config.json)"
            "Read(~/.netrc)"
            "Read(~/.npmrc)"
            "Read(~/.pypirc)"
            "Read(~/.git-credentials)"
            "Read(//**/.env)"
            "Read(//**/.env.*)"
          ];
          ask = [
            "Bash(sudo *)"
            "Bash(gh *)"
            "Bash(az *)"
            "Bash(aws *)"
            "Bash(gcloud *)"
            "Bash(kubectl *)"
            "Bash(docker *)"
            "Bash(podman *)"
            "Bash(ssh *)"
            "Bash(scp *)"
            "Bash(rsync *)"
          ];
        };
      };

      ".codex/AGENTS.md".source = ./codex/AGENTS.md;
      ".gemini/AGENTS.md".source = ./gemini/AGENTS.md;
    };
  };
}
