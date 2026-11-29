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

      # packages で公開する unfree 配布物のみ明示的に許可する（--impure 不要で nix run させるため）。
      unfreePkgs = import nixpkgs {
        inherit system;
        config.allowUnfreePredicate =
          pkg:
          builtins.elem (nixpkgs.lib.getName pkg) [
            "antigravity-cli"
          ];
      };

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
            lanzaboote.nixosModules.lanzaboote
            home-manager.nixosModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                backupFileExtension = "backup";
                users.user = import ./home/user.nix;
              };
            }
          ];
        };
    in
    {
      nixosConfigurations.o25l = mkHost "o25l";

      # ホスト構成の適用前（新規マシン導入時など）に `nix run .#antigravity-cli` で
      # 単体起動できるよう、digest 固定パッケージを公開する。
      packages.${system} = {
        antigravity-cli = unfreePkgs.callPackage ./pkgs/antigravity-cli.nix { };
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

      devShells.${system}.default = pkgs.mkShell { packages = devTools; };

      # nix flake check を唯一の検証入口とする。
      checks.${system} = {
        nixfmt = mkCheck "nixfmt" (runNixfmt self "--check");
        statix = mkCheck "statix" "statix check --ignore ${generatedFile} ${self}";
        deadnix = mkCheck "deadnix" "deadnix --fail --exclude '**/${generatedFile}' ${self}";

        # flake の source には .git が含まれないため、検査できるのは現在の内容だけ
        # である。履歴全体の走査は CI または手元での `gitleaks git` で行う。
        gitleaks = mkCheck "gitleaks" "gitleaks dir --no-banner --redact ${self}";
      };
    };
}
