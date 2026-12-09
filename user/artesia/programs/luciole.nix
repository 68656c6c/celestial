{ lib, osConfig, ... }:

lib.mkIf osConfig.programs.luciole.enable {
  programs.luciole = {
    enable = true;
    inherit (osConfig.programs.luciole) package;
  };
}
