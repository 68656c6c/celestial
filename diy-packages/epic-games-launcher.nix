{
  lib,
  appimageTools,
  sources,
}:

let
  pname = "epic-games-launcher";
  # nvfetcher keeps the version URL-encoded, as in the build's path
  version = lib.replaceStrings [ "%2B" ] [ "+" ] sources.epic-games-launcher.version;
  inherit (sources.epic-games-launcher) src;
  contents = appimageTools.extract { inherit pname version src; };
in

appimageTools.wrapType2 {
  inherit pname version src;

  # Windows games run through GE-Proton, which the launcher downloads; its
  # `proton` is a python script, and Wine's TLS (schannel) is gnutls
  extraPkgs = pkgs: [
    pkgs.python3
    pkgs.gnutls
  ];

  extraInstallCommands = ''
    install -m 444 -D ${contents}/${pname}.desktop -t $out/share/applications
    substituteInPlace $out/share/applications/${pname}.desktop \
      --replace-fail "Exec=EpicGamesLauncher" "Exec=${pname}"
    cp -r ${contents}/usr/share/icons $out/share
  '';

  meta = {
    description = "Epic Games Launcher";
    homepage = "https://store.epicgames.com";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
