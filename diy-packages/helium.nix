{
  lib,
  appimageTools,
  sources,
}:

appimageTools.wrapType2 rec {
  pname = "helium";
  inherit (sources.helium) version src;

  extraBwrapArgs = [ "--ro-bind-try /etc/egl /etc/egl" ];

  extraInstallCommands =
    let
      contents = appimageTools.extract { inherit pname version src; };
    in
    ''
      install -m 444 -D ${contents}/${pname}.desktop -t $out/share/applications
      cp -r ${contents}/usr/share/icons $out/share
    '';

  meta = with lib; {
    description = "Private, fast and honest web browser";
    homepage = "https://github.com/imputnet/helium-linux";
    license = licenses.gpl3;
    platforms = platforms.linux;
    sourceProvenance = with sourceTypes; [ binaryNativeCode ];
  };
}
