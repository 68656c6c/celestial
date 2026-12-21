{
  lib,
  buildFHSEnv,
  runCommand,
  brotli,
  makeDesktopItem,
  dconf,
  sources,
}:

let
  pname = "discord-phoenix";
  inherit (sources.discord-phoenix) version src;

  # The app ID of its windows
  appId = "com.discord.libdiscord";

  # Kept as Discord ships it: the client checks its files against integrity.json
  payload = runCommand "${pname}-payload-${version}" { nativeBuildInputs = [ brotli ]; } ''
    mkdir $out
    brotli -dc ${src} | tar -xf - --strip-components=1 -C $out files
  '';

  desktopItem = makeDesktopItem {
    name = appId;
    desktopName = "Discord Phoenix";
    genericName = "Instant Messenger";
    exec = "${pname} %u";
    icon = "discord"; # from the icon theme, the download has none
    startupWMClass = appId;
    categories = [
      "Network"
      "InstantMessaging"
    ];
  };
in

# Library list from NixOS/nixpkgs#600743. Drop this file for nixpkgs'
# discord-phoenix once that reaches a channel.
buildFHSEnv {
  inherit pname version;
  runScript = "${payload}/bin/discord-phoenix";

  targetPkgs =
    pkgs: with pkgs; [
      alsa-lib
      at-spi2-core
      cairo
      cups.lib
      dbus.lib
      expat
      libgbm
      libx11
      libxcomposite
      libxdamage
      libxext
      libxfixes
      libxkbcommon
      libxrandr
      nspr
      nss
      pango
      systemdLibs

      # opened by name at runtime
      curl.out
      fontconfig
      gdk-pixbuf
      glib
      glib-networking
      gst_all_1.gst-libav
      gst_all_1.gst-plugins-bad
      gst_all_1.gst-plugins-base
      gst_all_1.gst-plugins-good
      gst_all_1.gstreamer
      gtk3
      krb5.lib
      libglvnd
      libpulseaudio
      libva
      libxcb
      libxcursor
      pciutils
      pipewire
      speechd-minimal
      vulkan-loader
      wayland

      gsettings-desktop-schemas
      mesa
      shared-mime-info
      tzdata.out
      xdg-utils
      xkeyboard-config
      zenity
    ];

  profile = ''
    # Its timezone lookup follows one link only and otherwise lands on New York
    if [[ -L /.host-etc/localtime ]]; then
      ln -sfn "$(readlink /.host-etc/localtime)" /etc/localtime
    fi
    export TZDIR=/usr/share/zoneinfo
    export GIO_EXTRA_MODULES=${dconf.lib}/lib/gio/modules:/usr/lib/gio/modules''${GIO_EXTRA_MODULES:+:$GIO_EXTRA_MODULES}
  '';

  extraInstallCommands = ''
    mkdir -p $out/share
    ln -s ${desktopItem}/share/applications $out/share/applications
  '';

  meta = {
    description = "Discord's native desktop client";
    homepage = "https://discord.com";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = pname;
  };
}
