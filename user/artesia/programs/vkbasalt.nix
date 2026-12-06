{
  lib,
  osConfig,
  pkgs,
  ...
}:

# Steam launch options: ENABLE_VKBASALT=1 %command% (deutan), or add
# VKBASALT_CONFIG_FILE=$HOME/.config/vkBasalt/<name>.conf for protan or vibrance. Home toggles.
let
  reshade = "${pkgs.diy.reshade-shaders}/share/reshade";

  config = lines: {
    text = lib.concatLines (
      lines
      ++ [
        "reshadeTexturePath = ${reshade}/Textures"
        "reshadeIncludePath = ${reshade}/Shaders"
        "toggleKey = Home"
        "enableOnLaunch = True"
      ]
    );
  };

  daltonize =
    type:
    config [
      "effects = daltonize"
      "daltonize = ${reshade}/Shaders/Daltonize.fx"
      "Type = ${toString type}"
    ];
in
lib.mkIf osConfig.host.gaming.enable {
  xdg.configFile = {
    "vkBasalt/vkBasalt.conf" = daltonize 1;
    "vkBasalt/protan.conf" = daltonize 0;
    "vkBasalt/vibrance.conf" = config [
      "effects = vibrance"
      "vibrance = ${reshade}/Shaders/Colourfulness.fx"
      "colourfulness = 0.8"
    ];
  };
}
