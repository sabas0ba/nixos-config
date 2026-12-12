# home/user.nix のユーザ環境を、NixOS を導入していない環境で試すための OCI イメージ。
#
# ベースイメージを取得せず、固定済み nixpkgs から dockerTools で構築する。外部レジストリの
# 可変なタグに依存しないためである。起動時に home-manager の activation を実際に実行し、
# 実ホストと同じ手順でホームディレクトリを構成する（ファイル配置・nix-env による profile
# 登録・activation script の副作用を含めて確認できる）。
#
# 使用方法（docs/vm.md）:
#   nix build .#container-home && ./result | docker load
#   docker run --rm -it nixos-config-home:latest
{
  pkgs,
  home,
}:
let
  # 実ホストの主ユーザ（users.users.user、isNormalUser の既定）と同じ uid・gid とする。
  uid = 1000;
  gid = 100;

  nss = pkgs.fakeNss.override {
    extraPasswdLines = [ "user:x:${toString uid}:${toString gid}:user:/home/user:/bin/bash" ];
    extraGroupLines = [ "users:x:${toString gid}:" ];
  };

  # 単一ユーザの Nix として動作させる。nix-env はビルド（profile の buildenv）を伴うが、
  # コンテナ内では user namespace を作れない場合があるため sandbox を無効化する。
  # 依存はすべてイメージに含まれ、ネットワークを必要としない。
  nixConf = pkgs.writeTextDir "etc/nix/nix.conf" ''
    experimental-features = nix-command flakes
    sandbox = false
    build-users-group =
    substituters =
    flake-registry =
  '';

  entrypoint = pkgs.writeShellApplication {
    name = "container-entrypoint";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.util-linux
    ];
    text = ''
      # store の各パスと Nix DB は主ユーザの所有でイメージに含まれるが、/nix/store
      # ディレクトリ自体は dockerTools が root 所有で作成する。nix-env が新しいパスを
      # 追加できるよう root で所有者だけを移し、以降は主ユーザの権限で実行する。
      if [ "$(id -u)" -eq 0 ]; then
        chown ${toString uid}:${toString gid} /nix/store
        exec setpriv --reuid=${toString uid} --regid=${toString gid} --init-groups -- "$0" "$@"
      fi

      # 初回起動時のみ activation を実行する（コンテナを再利用した場合は再実行しない）。
      if [ ! -e "$HOME/.local/state/home-manager/gcroots/current-home" ]; then
        ${home.activationPackage}/activate
      fi
      exec "$@"
    '';
  };
in
pkgs.dockerTools.streamLayeredImage {
  name = "nixos-config-home";
  tag = "latest";

  contents = [
    pkgs.bashInteractive
    pkgs.coreutils
    pkgs.nix
    pkgs.cacert
    nss
    nixConf
    entrypoint
  ];

  # activation が nix-env を使うため、イメージ内の store を Nix DB に登録する。
  includeNixDB = true;

  # store の各パスを主ユーザの所有とし、activation を主ユーザの権限で実行する。
  inherit uid gid;
  uname = "user";
  gname = "users";

  extraCommands = ''
    mkdir -p home/user tmp
    chmod 1777 tmp
  '';
  # customisation layer（Nix DB・ホームディレクトリ）は uid・gid の対象外のため個別に移す。
  fakeRootCommands = ''
    chown -R ${toString uid}:${toString gid} nix/var home/user
  '';

  config = {
    # entrypoint が root で /nix/store の所有者を移した後に主ユーザへ切り替える。
    WorkingDir = "/home/user";
    Env = [
      "HOME=/home/user"
      "USER=user"
      "PATH=/home/user/.nix-profile/bin:/bin"
      "SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
      "TERM=xterm-256color"
    ];
    Entrypoint = [ (pkgs.lib.getExe entrypoint) ];
    Cmd = [
      "bash"
      "-l"
    ];
  };
}
