{
  lib,
  appimageTools,
  fetchurl,
  sources,
}:

let
  pname = "epic-games-launcher";
  inherit (sources.epic-games-launcher) version;
  # nvfetcher hashed the newest build through the download link, which moves
  # on with every release; the build's own URL keeps serving this one
  src = fetchurl {
    url = "https://content-download-egs.distro.on.epicgames.com/Builds/EGLv2/${
      lib.replaceStrings [ "+" ] [ "%2B" ] version
    }/Linux/EpicGamesLauncher-x86_64.AppImage";
    hash = sources.epic-games-launcher.src.outputHash;
  };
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
