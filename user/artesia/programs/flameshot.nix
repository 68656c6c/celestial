{ lib, osConfig, ... }:

# sway only: Umbriel's screenshots are grim, slurp and satty (umbriel.nix)
lib.mkIf osConfig.programs.sway.enable {
  services.flameshot = {
    enable = true;
    settings = {
      General = {
        showStartupLaunchMessage = false;
        startupLaunch = true;
      };
    };
  };
  systemd.user.services.flameshot.Install.WantedBy = lib.mkOverride 60 [ "sway-session.target" ];
}
