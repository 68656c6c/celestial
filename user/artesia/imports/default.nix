{ inputs, ... }:

{
  imports = [
    inputs.spicetify-nix.homeManagerModules.spicetify
    inputs.umbriel.homeModules.default
  ];
}
