# Claude Code CLI。nixpkgs（nixos-26.05）の収録版が古いため、公式配布物を digest 固定する。
#
# 更新元（公開後 7 日以上経過した版を manifest.json の buildDate で確認する）:
#   https://downloads.claude.ai/claude-code-releases/latest
#   https://downloads.claude.ai/claude-code-releases/<version>/manifest.json
#
# Bun single-file executable は patchelf で埋め込みペイロードが壊れるため、
# バイナリを加工せず動的リンカ経由で起動する。
{
  lib,
  stdenvNoCC,
  fetchurl,
  makeBinaryWrapper,
  alsa-lib,
  bubblewrap,
  glibc,
  procps,
  ripgrep,
  socat,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "claude-code";
  version = "2.1.330";

  src = fetchurl {
    url = "https://downloads.claude.ai/claude-code-releases/${finalAttrs.version}/linux-x64/claude";
    hash = "sha256-85DqoIFOahv/dMu0est0y5yJ0wztgJ/gr1rwDHv+jrs=";
  };

  dontUnpack = true;

  nativeBuildInputs = [ makeBinaryWrapper ];

  # Nix store は読み取り専用のため自己更新と導入チェックを無効化する。
  # プラグイン自動更新（FORCE_AUTOUPDATE_PLUGINS）は cooldown 規約に従い有効にしない。
  installPhase = ''
    runHook preInstall

    install -Dm755 "$src" "$out/libexec/claude-code/claude"

    makeWrapper "${glibc}/lib/ld-linux-x86-64.so.2" "$out/bin/claude" \
      --add-flags "$out/libexec/claude-code/claude" \
      --set DISABLE_AUTOUPDATER 1 \
      --set DISABLE_INSTALLATION_CHECKS 1 \
      --set USE_BUILTIN_RIPGREP 0 \
      --set-default CLAUDE_CODE_CERT_STORE system \
      --prefix LD_LIBRARY_PATH : ${
        lib.makeLibraryPath [
          glibc
          alsa-lib
        ]
      } \
      --prefix PATH : ${
        lib.makeBinPath [
          bubblewrap
          procps
          ripgrep
          socat
        ]
      }

    runHook postInstall
  '';

  meta = {
    description = "Claude Code: agentic coding tool in the terminal";
    homepage = "https://claude.com/product/claude-code";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
    mainProgram = "claude";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
