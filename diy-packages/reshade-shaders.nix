{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
}:

# ReShade shaders for vkBasalt: the slim set plus Colourfulness from legacy
let
  legacy = fetchFromGitHub {
    owner = "crosire";
    repo = "reshade-shaders";
    rev = "bcb5ba54199f4455026dd8ba66dc1b74461d3152";
    hash = "sha256-R8H127h/xiIgAogh6KjOA3Yg3A0dp6s6EjVnlnN1rRQ=";
  };
in

stdenvNoCC.mkDerivation {
  pname = "reshade-shaders";
  version = "0-unstable-2026-12-06";

  src = fetchFromGitHub {
    owner = "crosire";
    repo = "reshade-shaders";
    rev = "fd0022170615ce0d8162d219bff07232fa6dd84f";
    hash = "sha256-etLUys7rIxZzEdvT6Kmj593+G/UaJWpHdSSnfMZWZTg=";
  };

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/reshade
    cp -r Shaders Textures $out/share/reshade/
    cp ${legacy}/Shaders/Colourfulness.fx $out/share/reshade/Shaders/
    runHook postInstall
  '';

  meta = {
    description = "ReShade FX shaders";
    homepage = "https://github.com/crosire/reshade-shaders";
    license = lib.licenses.unfree;
    platforms = lib.platforms.all;
  };
}
