# Antigravity IDE（Google 公式 Linux x64 安定版の digest 固定パッケージ）。
#
# 固定済み nixpkgs（nixos-26.05）収録の antigravity 1.23.2 は同梱のローカル HTTP/2 用
# 自己署名証明書（extensions/antigravity/dist/languageServer/cert.pem）の有効期限が
# 2026-09-04 で切れており、Google 認証後の次回起動時に CERT_HAS_EXPIRED の再試行ループで
# ウィンドウがフリーズする。公開後 7 日以上経過した 2.x 安定版を SRI digest 固定で取得する。
#
# 更新確認先（公開後 7 日以上経過した安定版を選ぶ）:
#   https://antigravity-ide-auto-updater-974169037036.us-central1.run.app/api/update/linux-x64/stable/latest
{
  lib,
  stdenv,
  buildVscode,
  fetchurl,
  writeShellScript,
  coreutils,
  commandLineArgs ? "",
  useVSCodeRipgrep ? stdenv.hostPlatform.isDarwin,
}:
let
  version = "2.7.0";
  buildId = "4507555968450560";
  vscodeVersion = "1.107.0";

  basePkg = buildVscode {
    inherit
      commandLineArgs
      useVSCodeRipgrep
      version
      vscodeVersion
      ;
    pname = "antigravity-ide";

    executableName = "antigravity-ide";
    longName = "Antigravity IDE";
    shortName = "Antigravity IDE";
    libraryName = "antigravity-ide";
    iconName = "antigravity-ide";

    src = fetchurl {
      name = "Antigravity_IDE_${version}_linux-x64.tar.gz";
      url = "https://edgedl.me.gvt1.com/edgedl/release2/j0qc3/antigravity/stable/${version}-${buildId}/linux-x64/Antigravity%20IDE.tar.gz";
      hash = "sha256-k2CoZSHD5UmIRiVLdDsfMgN2jrrfZaF4vFSTlZNvel0=";
    };

    sourceRoot = "Antigravity IDE";

    tests = { };
    updateScript = null;

    customizeFHSEnv =
      args:
      args
      // {
        extraBwrapArgs = (args.extraBwrapArgs or [ ]) ++ [ "--tmpfs /opt/google/chrome" ];
        extraBuildCommands = (args.extraBuildCommands or "") + ''
          mkdir -p "$out/opt/google/chrome"
        '';
        runScript = writeShellScript "antigravity-ide-wrapper" ''
          for candidate in google-chrome-stable google-chrome chromium-browser chromium; do
            if target=$(command -v "$candidate"); then
              ${coreutils}/bin/ln -sf "$target" /opt/google/chrome/chrome
              break
            fi
          done
          exec ${args.runScript} "$@"
        '';
      };

    meta = {
      mainProgram = "antigravity-ide";
      description = "Agentic development platform, evolving the IDE into the agent-first era";
      homepage = "https://antigravity.google/product/antigravity-ide";
      downloadPage = "https://antigravity.google/download#antigravity-ide";
      changelog = "https://antigravity.google/docs/changelog?tab=ide";
      license = lib.licenses.unfree;
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      platforms = [ "x86_64-linux" ];
    };
  };
in
basePkg.overrideAttrs (old: {
  # 旧パッケージ名（`antigravity` コマンド）からも起動できるよう互換 symlink を添える。
  postInstall = (old.postInstall or "") + ''
    ln -s antigravity-ide "$out/bin/antigravity"
  '';
})
