{
  config,
  lib,
  pkgs,
  ...
}:

let
  home = config.home.homeDirectory;
  dirs = config.xdg.userDirs;

  places = [
    {
      title = "Home";
      href = "file://${home}";
      icon = "user-home";
    }
    {
      title = "desktop";
      href = "file://${dirs.desktop}";
      icon = "user-desktop";
    }
    {
      title = "documents";
      href = "file://${dirs.documents}";
      icon = "folder-documents";
    }
    {
      title = "downloads";
      href = "file://${dirs.download}";
      icon = "folder-downloads";
    }
    {
      title = "music";
      href = "file://${dirs.music}";
      icon = "folder-music";
    }
    {
      title = "pictures";
      href = "file://${dirs.pictures}";
      icon = "folder-pictures";
    }
    {
      title = "videos";
      href = "file://${dirs.videos}";
      icon = "folder-videos";
    }
    {
      title = "dotfiles";
      href = "file://${home}/.dotfiles";
      icon = "folder-git";
    }
    {
      title = "homelab";
      href = "file://${home}/.git/homelab";
      icon = "folder-git";
    }
    {
      title = "homepage";
      href = "file://${home}/.git/homepage";
      icon = "folder-git";
    }
    {
      title = "Network";
      href = "remote:/";
      icon = "folder-network";
    }
    {
      title = "Trash";
      href = "trash:/";
      icon = "user-trash";
    }
  ];

  bookmark = p: ''
    <bookmark href="${p.href}">
     <title>${p.title}</title>
     <info>
      <metadata owner="http://freedesktop.org">
       <bookmark:icon name="${p.icon}"/>
      </metadata>
     </info>
    </bookmark>
  '';

  # kde_places_version 4 is current KIO: an older one makes it add its default
  # places back, which point at ~/Documents, ~/Downloads and so on
  xbel = pkgs.writeText "user-places.xbel" ''
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE xbel>
    <xbel xmlns:bookmark="http://www.freedesktop.org/standards/desktop-bookmarks" xmlns:kdepriv="http://www.kde.org/kdepriv" xmlns:mime="http://www.freedesktop.org/standards/shared-mime-info">
     <info>
      <metadata owner="http://www.kde.org">
       <kde_places_version>4</kde_places_version>
      </metadata>
     </info>
    ${lib.concatMapStrings bookmark places}</xbel>
  '';
in
{
  # A copy, not a store link: Dolphin writes to this file (devices, reordering)
  # and fails on a read-only one. Each switch resets it to this list.
  home.activation.dolphinPlaces = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    $DRY_RUN_CMD ${pkgs.coreutils}/bin/install -D -m 0644 ${xbel} "${config.xdg.dataHome}/user-places.xbel"
  '';

  # The same folders in GTK's file picker, which shows Home on its own
  gtk.gtk3.bookmarks = map (p: "${p.href} ${p.title}") (
    lib.filter (p: lib.hasPrefix "file://" p.href && p.title != "Home") places
  );
}
