{
  inputs = {
    # ブランチ名による参照は flake.lock が無い環境で取得結果が変動するため使用しない。
    # 更新は rev を明示して書き換え、flake.lock を同一のコミットに含める。
    nixpkgs.url = "github:NixOS/nixpkgs/5b31ff946309736077f0c4ee23bb85d0a0a1c181"; # nixos-26.05
    home-manager = {
      url = "github:nix-community/home-manager/6480d7d8533b88c78cc6dcda395ab89cd546e450"; # release-26.05
      inputs.nixpkgs.follows = "nixpkgs";
    };
    lanzaboote = {
      url = "github:nix-community/lanzaboote/7c9a54a7f87b4539ddbd8bda09a8a5f5f9361aa9"; # v1.1.0
      inputs.nixpkgs.follows = "nixpkgs";
      # 開発用フックの入力はモジュール評価に不要なため lock から除外する。
      inputs.pre-commit.follows = "";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      lanzaboote,
      ...
    }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      # packages / bootstrap shell で公開する unfree 配布物のみ明示的に許可する。
      unfreePkgs = import nixpkgs {
        inherit system;
        config.allowUnfreePredicate =
          pkg:
          builtins.elem (nixpkgs.lib.getName pkg) [
            "antigravity-cli"
            "claude-code"
            "google-chrome"
          ];
      };

      telemetry = import ./modules/common/telemetry.nix;
      antigravityCli = unfreePkgs.callPackage ./pkgs/antigravity-cli.nix { };
      claudeCode = unfreePkgs.callPackage ./pkgs/claude-code.nix { };

      # 開発シェルと checks で同じ集合を使い、ローカルと CI の差を作らない。
      devTools = [
        pkgs.nixfmt
        pkgs.statix
        pkgs.deadnix
        pkgs.gitleaks
      ];

      # hardware-configuration.nix は nixos-generate-config の生成物であり、整形や
      # 記法の修正を加えると再生成結果と比較できなくなるため検査対象から除外する。
      generatedFile = "hardware-configuration.nix";

      # nixfmt はディレクトリを再帰しないため、対象を列挙して渡す。
      runNixfmt = root: args: ''
        find ${root} -type d \( -name .git -o -name .direnv -o -name .work \) -prune \
          -o -type f -name '${generatedFile}' -prune \
          -o -type f -name '*.nix' -print0 | xargs -0 -r nixfmt ${args}
      '';

      mkCheck =
        name: command:
        pkgs.runCommand "check-${name}" { nativeBuildInputs = devTools; } ''
          ${command}
          touch $out
        '';

      mkHost =
        host:
        nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            ./hosts/${host}
            ./modules/nixos/vm-variant.nix
            lanzaboote.nixosModules.lanzaboote
            home-manager.nixosModules.home-manager
            {
              # 起動中の世代がどの nixos-config コミットから構築されたかを記録する
              # （シェルプロンプトおよび nixos-version --configuration-revision から参照）。
              system.configurationRevision = self.rev or self.dirtyRev or null;
              environment.etc."nixos-config-rev".text = self.shortRev or self.dirtyShortRev or "dirty";

              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                backupFileExtension = "backup";
                users.user = import ./home/user.nix;
              };
            }
          ];
        };
      # home/user.nix を standalone の home-manager で評価した、コンテナ検証用の構成。
      homeContainer = home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        modules = [
          ./home/user.nix
          ./container/home.nix
        ];
      };

      # 実ホスト構成の VM（modules/nixos/vm-variant.nix）を起動する app。
      # VM の状態ディスクは既定でリポジトリの .work/vm/ に置き、リポジトリ外を汚さない。
      mkVmApp =
        host:
        let
          vm = self.nixosConfigurations.${host}.config.system.build.vm;
          runner = pkgs.writeShellApplication {
            name = "vm-${host}";
            runtimeInputs = [ pkgs.git ];
            # 既定のディスク保存先は、本リポジトリ内で実行した場合はルートの .work/vm/、
            # それ以外（リポジトリ外・flake 参照での実行）は XDG state ディレクトリとする。
            # 実行ディレクトリへの相対パスにすると、実行場所ごとに .work/ が作られるため。
            text = ''
              if [ -z "''${NIX_DISK_IMAGE:-}" ]; then
                top="$(git rev-parse --show-toplevel 2>/dev/null || true)"
                if [ -n "$top" ] && [ -f "$top/flake.nix" ] && [ -d "$top/hosts/${host}" ]; then
                  NIX_DISK_IMAGE="$top/.work/vm/${host}.qcow2"
                else
                  NIX_DISK_IMAGE="''${XDG_STATE_HOME:-$HOME/.local/state}/nixos-config/vm/${host}.qcow2"
                fi
              fi
              mkdir -p "$(dirname "$NIX_DISK_IMAGE")"
              export NIX_DISK_IMAGE
              exec ${vm}/bin/run-${host}-vm "$@"
            '';
          };
        in
        {
          type = "app";
          program = nixpkgs.lib.getExe runner;
          meta.description = "${host} のホスト構成を QEMU VM として起動する";
        };

      # デスクトップ・NVIDIA・Secure Boot・仮想化を含まない最小ヘッドレス構成。
      # 実ホスト一覧（nixosConfigurations）には載せず、checks.eval-minimal で
      # base.nix・ssh.nix の独立評価と assertions 通過を検証するために用いる。
      minimalHost = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [
          ./modules/nixos/base.nix
          ./modules/nixos/ssh.nix
          {
            networking.hostName = "minimal";
            fileSystems."/" = {
              device = "/dev/disk/by-label/nixos";
              fsType = "btrfs";
            };
            system.stateVersion = "26.05";
          }
        ];
      };
    in
    {
      nixosConfigurations = {
        e14 = mkHost "e14";
        o25l = mkHost "o25l";
      };

      # ホスト構成の適用前（新規マシン導入時など）に `nix run .#<name>` で
      # 単体起動できるよう、導入用パッケージを公開する。
      # vm-e2e は手元・CI から `nix build -L '.#vm-e2e'` で実行する VM E2E テスト。
      packages.${system} = {
        antigravity-cli = antigravityCli;
        claude-code = claudeCode;
        inherit (unfreePkgs) codex google-chrome vim;
        vm-e2e = import ./tests/e2e.nix {
          inherit pkgs home-manager;
        };
        # home/user.nix のユーザ環境を試す OCI イメージ（container/image.nix）。
        # `./result | docker load` で読み込む。
        container-home = import ./container/image.nix {
          inherit pkgs;
          home = homeContainer;
        };
      };

      # `nix run .#vm-<host>` で実ホスト構成を VM として起動する（docs/vm.md）。
      apps.${system} = {
        vm-e14 = mkVmApp "e14";
        vm-o25l = mkVmApp "o25l";
      };

      formatter.${system} = pkgs.writeShellApplication {
        name = "fmt";
        runtimeInputs = [
          pkgs.nixfmt
          pkgs.findutils
        ];
        text = ''
          if [ "$#" -eq 0 ]; then
            set -- .
          fi
          ${runNixfmt "\"$@\"" ""}
        '';
      };

      devShells.${system} = {
        default = pkgs.mkShell { packages = devTools; };

        # 新規ホスト導入前の作業シェル（CI が使う default とは分離する）。
        # ホスト適用前でも agy / claude / codex / google-chrome / vim と
        # telemetry 無効化環境変数をまとめて利用する。
        bootstrap = pkgs.mkShell {
          packages = devTools ++ [
            antigravityCli
            claudeCode
            unfreePkgs.codex
            unfreePkgs.google-chrome
            unfreePkgs.vim
            pkgs.git
            pkgs.gh
          ];
          env = telemetry;
        };
      };

      # nix flake check を唯一の検証入口とする。
      checks.${system} = {
        nixfmt = mkCheck "nixfmt" (runNixfmt self "--check");
        statix = mkCheck "statix" "statix check --ignore ${generatedFile} ${self}";
        deadnix = mkCheck "deadnix" "deadnix --fail --exclude '**/${generatedFile}' ${self}";

        # flake の source には .git が含まれないため、検査できるのは現在の内容だけ
        # である。履歴全体の走査は CI または手元での `gitleaks git` で行う。
        gitleaks = mkCheck "gitleaks" "gitleaks dir --no-banner --redact ${self}";

        # base.nix・ssh.nix のみ（ヘッドレス・非 Secure Boot）のモジュール独立性を評価レベルで検証する。
        # 実ビルドは行わず toplevel.drvPath の評価と assertions 通過のみを強制する。
        eval-minimal = pkgs.runCommand "check-eval-minimal" { } ''
          printf '%s\n' ${nixpkgs.lib.escapeShellArg (builtins.unsafeDiscardStringContext minimalHost.config.system.build.toplevel.drvPath)} > "$out"
        '';

        # telemetry.excludeVariables で指定した変数だけが pam_env から外れることを評価レベルで検証する。
        eval-telemetry-exclude =
          let
            excluded = [
              "DISABLE_TELEMETRY"
              "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"
            ];
            host = minimalHost.extendModules {
              modules = [ { telemetry.excludeVariables = excluded; } ];
            };
            vars = host.config.environment.sessionVariables;
            pamEnv = host.config.environment.etc."pam/environment".text;
            ok =
              builtins.all (n: !(vars ? ${n}) && !(nixpkgs.lib.hasInfix n pamEnv)) excluded
              && vars.DO_NOT_TRACK == "1"
              && minimalHost.config.environment.sessionVariables.DISABLE_TELEMETRY == "1";
          in
          assert nixpkgs.lib.assertMsg ok
            "telemetry.excludeVariables が environment.sessionVariables に反映されていない";
          pkgs.runCommand "check-eval-telemetry-exclude" { } ''
            touch "$out"
          '';
      };
    };
}
