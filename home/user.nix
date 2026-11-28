{ pkgs, ... }: {
  home.stateVersion = "26.05";
  xdg.userDirs = {
    enable = true;
    createDirectories = true;
  };
  programs.git = {
    enable = true;
    userName = "sabas0ba";
    userEmail = "sabas0ba@outlook.com";
  };
  home.packages = with pkgs; [
    google-chrome
    claude-code
  ];
}
