{
  config,
  lib,
  osConfig,
  ...
}:

let
  home = config.home.homeDirectory;
  dirs = config.xdg.userDirs;
in
lib.mkIf osConfig.programs.luciole.enable {
  programs.luciole = {
    enable = true;
    inherit (osConfig.programs.luciole) package;
  };

  # Luciole's pinned folders, shared with GTK's file picker. The file is a
  # store link, which Luciole reads but won't write: pins change here.
  gtk.gtk3.bookmarks = [
    "file://${dirs.desktop} desktop"
    "file://${dirs.documents} documents"
    "file://${dirs.download} downloads"
    "file://${dirs.music} music"
    "file://${dirs.pictures} pictures"
    "file://${dirs.videos} videos"
    "file://${home}/.dotfiles dotfiles"
    "file://${home}/.git/homelab homelab"
    "file://${home}/.git/homepage homepage"
  ];
}
