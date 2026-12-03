{ lib, ... }:

{
  imports = map (file: ./${file}) (
    lib.filter (name: lib.hasSuffix ".nix" name && name != "default.nix") (
      builtins.attrNames (builtins.readDir ./.)
    )
  );
}
