{
  lib,
  appimageTools,
  sources,
}:

appimageTools.wrapType2 rec {
  pname = "zen";
  inherit (sources.zen-browser) version src;

  # buildFHSEnv links only a fixed list of /etc entries, so without this Zen
  # never sees the policies in /etc/zen.
  extraBwrapArgs = [
    "--unsetenv GDK_BACKEND"
    "--symlink /.host-etc/zen /etc/zen"
  ];

  extraInstallCommands =
    let
      contents = appimageTools.extract { inherit pname version src; };
    in
    ''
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
