{ pkgs, sources }:

let
  inherit (pkgs) lib;
  callPackage = lib.callPackageWith (pkgs // { inherit sources; });

  packageFiles = lib.filter (name: lib.hasSuffix ".nix" name && name != "default.nix") (
    builtins.attrNames (builtins.readDir ./.)
  );
in

lib.genAttrs' packageFiles (
  file: lib.nameValuePair (lib.removeSuffix ".nix" file) (callPackage ./${file} { })
)
