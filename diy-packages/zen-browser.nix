{
  lib,
  appimageTools,
  sources,
  writeText,
}:

let
  pname = "zen";
  inherit (sources.zen-browser) version;

  # Text colour of the Spaces from the light or dark scheme, not from each
  # Space's own colour: noctalia's theme gives every Space the same background.
  # The policies in /etc/zen can't set zen.* preferences.
  autoconfig = writeText "zen-autoconfig.js" ''
    pref("general.config.filename", "zen.cfg");
    pref("general.config.obscure_value", 0);
  '';
  # The first line of an autoconfig file is skipped
  config = writeText "zen.cfg" ''
    //
    defaultPref("zen.theme.use-system-colors", true);
  '';

  contents = appimageTools.extract {
    inherit pname version;
    inherit (sources.zen-browser) src;
    postExtract = ''
      install -m 444 ${autoconfig} $out/defaults/pref/autoconfig.js
      install -m 444 ${config} $out/zen.cfg
    '';
  };
in
appimageTools.wrapAppImage {
  inherit pname version;
  src = contents;

  # buildFHSEnv links only a fixed list of /etc entries, so without this Zen
  # never sees the policies in /etc/zen.
  extraBwrapArgs = [
    "--unsetenv GDK_BACKEND"
    "--symlink /.host-etc/zen /etc/zen"
  ];

  extraInstallCommands = ''
    install -m 444 -D ${contents}/${pname}.desktop -t $out/share/applications
    cp -r ${contents}/usr/share/icons $out/share
  '';

  meta = with lib; {
    description = "Welcome to a calmer internet";
    homepage = "https://github.com/zen-browser/desktop";
    license = licenses.mpl20;
    platforms = platforms.linux;
    sourceProvenance = with sourceTypes; [ binaryNativeCode ];
  };
}
