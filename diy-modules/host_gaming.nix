{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.host.gaming;
in

{
  options.host.gaming.enable = lib.mkEnableOption "the game launchers: Steam with Millennium and vkBasalt, Heroic, the Epic Games Launcher, Bottles, DOSBox-X and the 32-bit graphics and audio libraries they need";

  config = lib.mkIf cfg.enable {
    programs.steam = {
      enable = true;
      package = pkgs.steamWithMillennium;
      extest.enable = true; # steam input in wayland
      extraPackages = [ pkgs.vkbasalt ];
    };

    environment.systemPackages = with pkgs; [
      heroic
      diy.epic-games-launcher
      bottles
      dosbox-x
    ];

    services.pipewire.alsa.support32Bit = true;
  };
}
