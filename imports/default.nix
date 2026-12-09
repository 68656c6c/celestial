{ inputs, ... }:

{
  imports = [
    inputs.home-manager.nixosModules.home-manager
    inputs.sops-nix.nixosModules.sops
    inputs.disko.nixosModules.disko
    inputs.lanzaboote.nixosModules.lanzaboote
    inputs.cachyos-kernel.nixosModules.epic-eac
    inputs.umbriel.nixosModules.default
    inputs.luciole.nixosModules.default
    ../diy-modules
  ];
}
