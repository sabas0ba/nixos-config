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
    # 導入時のディスク分割・暗号化（modules/disko/）。
    disko = {
      url = "github:nix-community/disko/de5708739256238fb912c62f03988815db89ec9a"; # v1.13.0
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Raspberry Pi 5 のカーネル・ファームウェア・ブートローダ（hosts/agentbox-aarch64-rpi5）。
    nixos-raspberrypi = {
      url = "github:nvmd/nixos-raspberrypi/16e7150a4aea0578871ed6ffeb6a5c121bcee441"; # nixos-26.05
      inputs = {
        nixpkgs.follows = "nixpkgs";
        # 本構成で使わない入力を lock から外す。
        argononed.follows = "";
        nixos-images.follows = "";
        flake-compat.follows = "";
      };
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      lanzaboote,
      disko,
      nixos-raspberrypi,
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
            "google-chrome"
          ];
      };

      telemetry = import ./modules/common/telemetry.nix;
      provisionTools = pkgs.callPackage ./pkgs/provision { };
      vmScreenshot = pkgs.callPackage ./pkgs/vm-screenshot { };
      provisionTest = pkgs.callPackage ./tests/provision { };
      gceTest = pkgs.callPackage ./tests/gce { };
      ykVault = pkgs.callPackage ./pkgs/yk-vault { };
      ykVaultTest = pkgs.callPackage ./tests/yk-vault { inherit ykVault; };
      envHelp = pkgs.callPackage ./pkgs/env-help { };
      envHelpTest = pkgs.callPackage ./tests/env-help {
        inherit envHelp;
        appNames = builtins.attrNames self.apps.${system};
      };
      antigravityCli = unfreePkgs.callPackage ./pkgs/antigravity-cli.nix { };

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

      # 全ホスト共通。
      commonModules = [
        {
          # 起動中の世代の構築元コミット（シェルプロンプト、nixos-version --configuration-revision）。
          system.configurationRevision = self.rev or self.dirtyRev or null;
          environment.etc."nixos-config-rev".text = self.shortRev or self.dirtyShortRev or "dirty";
        }
      ];

      # デスクトップホスト（x86_64）。
      mkHost =
        host:
        nixpkgs.lib.nixosSystem {
          inherit system;
          modules = commonModules ++ [
            ./hosts/${host}
            ./modules/nixos/vm-variant.nix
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

      # エージェント常駐用の x86_64 ホスト（docs/remote-setup.md）。home/user.nix は適用しない。
      mkAgentHost =
        host:
        nixpkgs.lib.nixosSystem {
          inherit system;
          modules = commonModules ++ [
            ./hosts/${host}
            lanzaboote.nixosModules.lanzaboote
            disko.nixosModules.disko
          ];
        };

      # エージェント常駐用の Raspberry Pi 5。nixpkgs は本リポジトリの rev に揃え、
      # 配布元のバイナリキャッシュは使わない（カーネル等は手元か導入先でビルドする）。
      mkPiHost =
        host:
        nixos-raspberrypi.lib.nixosSystem {
          inherit nixpkgs;
          trustCaches = false;
          modules = commonModules ++ [
            ./hosts/${host}
            disko.nixosModules.disko
          ];
        };

      # エージェント常駐用の GCE インスタンス。イメージ（system.build.gceImage）で導入する。
      agentboxX86_64Gce = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = commonModules ++ [ ./hosts/agentbox-x86-64-gce ];
      };

      # agentbox-aarch64-rpi5 の導入手順を aarch64 の UEFI VM で検証する構成（tests/provision）。
      agentboxAarch64Vm = nixpkgs.lib.nixosSystem {
        modules = commonModules ++ [
          ./hosts/agentbox-aarch64-vm
          disko.nixosModules.disko
        ];
      };

      # 導入用起動媒体（modules/nixos/installer.nix）。
      mkInstallerIso =
        hostSystem:
        nixpkgs.lib.nixosSystem {
          modules = [
            "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix"
            ./modules/nixos/installer.nix
            { nixpkgs.hostPlatform = hostSystem; }
          ];
        };
      installerIso = mkInstallerIso system;
      installerRpi5 = nixos-raspberrypi.lib.nixosInstaller {
        inherit nixpkgs;
        trustCaches = false;
        modules = [
          nixos-raspberrypi.nixosModules.raspberry-pi-5.base
          ./modules/nixos/installer.nix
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
              qmp_sock="''${VM_QMP_SOCKET:-$(dirname "$NIX_DISK_IMAGE")/${host}.qmp}"
              export NIX_DISK_IMAGE
              exec ${vm}/bin/run-${host}-vm -qmp "unix:$qmp_sock,server=on,wait=off" "$@"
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
      # base.nix・ssh.nix・tailscale.nix の独立評価と assertions 通過を検証するために用いる。
      minimalHost = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [
          ./modules/nixos/base.nix
          ./modules/nixos/ssh.nix
          ./modules/nixos/tailscale.nix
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
        gmp2 = mkHost "gmp2";
        o25l = mkHost "o25l";
        agentbox-x86-64-pc = mkAgentHost "agentbox-x86-64-pc";
        agentbox-aarch64-rpi5 = mkPiHost "agentbox-aarch64-rpi5";
        agentbox-x86-64-gce = agentboxX86_64Gce;
        # 検証専用。
        agentbox-aarch64-vm = agentboxAarch64Vm;
      };

      # ホスト構成の適用前（新規マシン導入時など）に `nix run .#<name>` で
      # 単体起動できるよう、導入用パッケージを公開する。
      # vm-e2e は手元・CI から `nix build -L '.#vm-e2e'` で実行する VM E2E テスト。
      packages.${system} = {
        inherit (provisionTools) provision unlock;
        yk-vault = ykVault;
        env-help = envHelp;
        # x86_64 機向けの導入用起動媒体。
        installer-iso = installerIso.config.system.build.isoImage;
        # agentbox-x86-64-gce の取り込み用イメージ（docs/gce.md）。
        gce-image = agentboxX86_64Gce.config.system.build.gceImage;
        antigravity-cli = antigravityCli;
        inherit (unfreePkgs) google-chrome vim;
        vm-e2e = import ./tests/e2e.nix {
          inherit pkgs home-manager;
        };
        vm-desktop-e2e = import ./tests/desktop-e2e.nix {
          inherit pkgs home-manager;
        };
        # home/user.nix のユーザ環境を試す OCI イメージ（container/image.nix）。
        # `./result | docker load` で読み込む。
        container-home = import ./container/image.nix {
          inherit pkgs;
          home = homeContainer;
        };
      };

      # aarch64 向けの導入用起動媒体。aarch64 のビルド環境が必要。
      packages.aarch64-linux = {
        # Raspberry Pi 5 向け（SD カードイメージ）。
        installer-rpi5 = installerRpi5.config.system.build.sdImage;
        # UEFI 機向け（ISO）。agentbox-aarch64-vm の検証に使う。
        installer-iso = (mkInstallerIso "aarch64-linux").config.system.build.isoImage;
      };

      # `nix run .#vm-<host>` で実ホスト構成を VM として起動する（docs/vm.md）。
      apps.${system} = {
        vm-gmp2 = mkVmApp "gmp2";
        vm-o25l = mkVmApp "o25l";
        # nix run .#vm-screenshot -- <host> [output.png]
        vm-screenshot = {
          type = "app";
          program = nixpkgs.lib.getExe vmScreenshot;
          inherit (vmScreenshot) meta;
        };
        # nix run .#provision -- <host> <address>
        provision = {
          type = "app";
          program = nixpkgs.lib.getExe provisionTools.provision;
          inherit (provisionTools.provision) meta;
        };
        unlock = {
          type = "app";
          program = nixpkgs.lib.getExe provisionTools.unlock;
          inherit (provisionTools.unlock) meta;
        };
        yk-vault = {
          type = "app";
          program = nixpkgs.lib.getExe ykVault;
          inherit (ykVault) meta;
        };
        help = {
          type = "app";
          program = nixpkgs.lib.getExe envHelp;
          inherit (envHelp) meta;
        };
        # 導入の通し検証（Secure Boot・TPM2 付き VM）。
        test-provision = {
          type = "app";
          program = nixpkgs.lib.getExe provisionTest;
          inherit (provisionTest) meta;
        };
        # GCE 用イメージの起動検証（1 GiB メモリの VM）。
        test-gce-image = {
          type = "app";
          program = nixpkgs.lib.getExe gceTest;
          inherit (gceTest) meta;
        };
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
        # ホスト適用前でも agy / google-chrome / vim と
        # telemetry 無効化環境変数をまとめて利用する。
        bootstrap = pkgs.mkShell {
          packages = devTools ++ [
            antigravityCli
            unfreePkgs.google-chrome
            unfreePkgs.vim
            pkgs.git
            pkgs.gh
            ykVault
            envHelp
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

        # 導入・検証用スクリプトのビルド（bash -n と shellcheck）および単体テスト。
        inherit (provisionTools) provision unlock;
        vm-screenshot = vmScreenshot;
        yk-vault = ykVault;
        test-yk-vault = ykVaultTest;
        env-help = envHelp;
        test-env-help = envHelpTest;
        test-provision = provisionTest;
        test-gce-image = gceTest;

        # packages.aarch64-linux は実行システム以外のため flake check の対象外となる。
        # 各属性の drvPath を評価し、評価エラーと assertions を検出する（ビルドはしない）。
        eval-aarch64-packages = pkgs.writeText "check-eval-aarch64-packages" (
          nixpkgs.lib.concatMapStrings (p: builtins.unsafeDiscardStringContext p.drvPath + "\n") (
            builtins.attrValues self.packages.aarch64-linux
          )
        );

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

        # SSH 鍵の強度ポリシー（P-384 / P-521 限定、Ed25519・P-256・RSA 拒否）および
        # desktop/laptop の Avahi 区分・Tailscale 経由 SSH 着信除外を評価レベルで検証する。
        eval-ssh-policy =
          let
            sshPolicy = import ./modules/common/ssh-policy.nix;
            sshKeys = import ./modules/common/ssh-keys.nix;
            sshdSettings = minimalHost.config.services.openssh.settings;
            sshdHostKeys = minimalHost.config.services.openssh.hostKeys;
            o25lCfg = self.nixosConfigurations.o25l.config;
            gmp2Cfg = self.nixosConfigurations.gmp2.config;
            gceCfg = self.nixosConfigurations.agentbox-x86-64-gce.config;
            ok =
              builtins.all sshPolicy.isAllowedPublicKey sshKeys
              && !(sshPolicy.isAllowedPublicKey "ssh-ed25519 AAAA user@test")
              && !(sshPolicy.isAllowedPublicKey "ecdsa-sha2-nistp256 AAAA user@test")
              && !(sshPolicy.isAllowedPublicKey "ssh-rsa AAAA user@test")
              && (sshPolicy.isAllowedPublicKey "ecdsa-sha2-nistp384 AAAA user@test")
              && (sshPolicy.isAllowedPublicKey "ecdsa-sha2-nistp521 AAAA user@test")
              && nixpkgs.lib.hasInfix "ecdsa-sha2-nistp384" sshdSettings.PubkeyAcceptedAlgorithms
              && !(nixpkgs.lib.hasInfix "ssh-ed25519" sshdSettings.PubkeyAcceptedAlgorithms)
              && !(nixpkgs.lib.hasInfix "nistp256" sshdSettings.PubkeyAcceptedAlgorithms)
              && builtins.length sshdHostKeys == 1
              && (builtins.head sshdHostKeys).type == "ecdsa"
              && (builtins.head sshdHostKeys).bits == 384
              && o25lCfg.services.avahi.enable
              && builtins.elem 5353 o25lCfg.networking.firewall.allowedUDPPorts
              && !gmp2Cfg.services.avahi.enable
              && !(builtins.elem 5353 gmp2Cfg.networking.firewall.allowedUDPPorts)
              && o25lCfg.ssh.firewallExcludeInterfaces == [ "tailscale0" ]
              && gmp2Cfg.ssh.firewallExcludeInterfaces == [ "tailscale0" ]
              && gceCfg.services.tailscale.enable
              && !gceCfg.services.tailscale.openFirewall
              && !gceCfg.services.avahi.enable
              && gceCfg.ssh.firewallInterfaces == [ "tailscale0" ]
              && gceCfg.ssh.firewallExcludeInterfaces == [ ]
              && gceCfg.networking.firewall.allowedTCPPorts == [ ]
              && gceCfg.networking.firewall.allowedUDPPorts == [ ];
          in
          assert nixpkgs.lib.assertMsg ok "SSH 鍵強度・Avahi 区分・Tailscale 除外ポリシーに違反する設定が検出された";
          pkgs.runCommand "check-eval-ssh-policy" { } ''
            touch "$out"
          '';

        # modules/home/ssh.nix の ssh-keygen ラッパー、openssh との buildEnv 非衝突、
        # 生成される ~/.ssh/config（ssh -G）および sshd_config（sshd -t）を検証する。
        test-ssh-keygen =
          let
            sshHome = import ./modules/home/ssh.nix {
              inherit pkgs;
              inherit (nixpkgs) lib;
            };
            sshClientEnv = pkgs.buildEnv {
              name = "check-ssh-home-env";
              paths = [ pkgs.openssh ] ++ sshHome.home.packages;
            };
            sshClientCfg =
              self.nixosConfigurations.gmp2.config.home-manager.users.user.home.file.".ssh/config".source;
            sshdCfg = minimalHost.config.environment.etc."ssh/sshd_config".source;
            gceSshFwOpen =
              self.nixosConfigurations.agentbox-x86-64-gce.config.systemd.services.sshd-firewall.serviceConfig.ExecStart;
            gmp2SshFwOpen =
              self.nixosConfigurations.gmp2.config.systemd.services.sshd-firewall.serviceConfig.ExecStart;
          in
          pkgs.runCommand "check-ssh-keygen-guard"
            {
              nativeBuildInputs = [ sshClientEnv ];
            }
            ''
              set -euo pipefail
              test -x ${sshClientEnv}/bin/ssh
              test -x ${sshClientEnv}/bin/ssh-keygen
              test -f ${sshClientEnv}/lib/opensc-pkcs11.so

              if ssh-keygen -q -t ed25519 -N "" -f "$TMPDIR/weak_ed25519" 2>/dev/null; then
                echo "expected ed25519 rejection" >&2
                exit 1
              fi
              if ssh-keygen -q -t rsa -b 4096 -N "" -f "$TMPDIR/weak_rsa" 2>/dev/null; then
                echo "expected rsa rejection" >&2
                exit 1
              fi
              if ssh-keygen -q -t ecdsa -b 256 -N "" -f "$TMPDIR/weak_p256" 2>/dev/null; then
                echo "expected p256 rejection" >&2
                exit 1
              fi

              ssh-keygen -q -t ecdsa -b 384 -N "" -f "$TMPDIR/ok_p384"
              grep -q '^ecdsa-sha2-nistp384 ' "$TMPDIR/ok_p384.pub"

              ssh-keygen -q -N "" -f "$TMPDIR/ok_default"
              grep -q '^ecdsa-sha2-nistp384 ' "$TMPDIR/ok_default.pub"

              ssh-keygen -l -f "$TMPDIR/ok_p384.pub" >/dev/null

              ssh -G -F ${sshClientCfg} user@192.0.2.1 > "$TMPDIR/ssh-g.out"
              grep -qx "hostkeyalgorithms ecdsa-sha2-nistp384,ecdsa-sha2-nistp521" "$TMPDIR/ssh-g.out"
              grep -qx "pubkeyacceptedalgorithms ecdsa-sha2-nistp384,ecdsa-sha2-nistp521" "$TMPDIR/ssh-g.out"
              grep -q "^pkcs11provider .*/opensc-pkcs11\.so$" "$TMPDIR/ssh-g.out"

              sed "s|/etc/ssh/ssh_host_ecdsa_key|$TMPDIR/ok_p384|" ${sshdCfg} > "$TMPDIR/sshd_config"
              ${pkgs.openssh}/bin/sshd -t -f "$TMPDIR/sshd_config"

              # GCE は tailscale0 経由のみ許可し、gmp2 は tailscale0 を明示除外すること。
              grep -Fq -- "-A nixos-fw-sshd -i tailscale0 -p tcp --dport 22 -j ACCEPT" ${gceSshFwOpen}
              if grep -Fq -- "-A nixos-fw-sshd -p tcp --dport 22 -j ACCEPT" ${gceSshFwOpen}; then
                echo "GCE must not accept SSH on all interfaces" >&2
                exit 1
              fi
              grep -Fq -- "-A nixos-fw-sshd -i tailscale0 -j RETURN" ${gmp2SshFwOpen}

              touch "$out"
            '';
      };
    };
}
