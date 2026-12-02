{
  config,
  lib,
  ...
}:

let
  secrets = builtins.readFile ../secrets/secrets.yaml;

  # Use the secrets only when this host can really decrypt them: its key must
  # be in .sops.yaml AND secrets.yaml must have been re-encrypted for it
  # (sops updatekeys). A key that is only listed locks the user out, because
  # the password file never appears.
  hostKey =
    let
      line = lib.findFirst (lib.hasInfix "&host_${config.networking.hostName} ") null (
        lib.splitString "\n" (builtins.readFile ../.sops.yaml)
      );
    in
    if line == null then null else lib.findFirst (lib.hasPrefix "age1") null (lib.splitString " " line);
  readable = hostKey != null && lib.hasInfix hostKey secrets;
in

{
  options.host.secrets = {
    readable = lib.mkOption {
      type = lib.types.bool;
      readOnly = true;
      default = readable;
      description = "Whether this host can decrypt secrets/secrets.yaml.";
    };

    has = lib.mkOption {
      type = lib.types.functionTo lib.types.bool;
      readOnly = true;
      # top-level keys only; the leading newline lets the first line match
      default = name: readable && lib.hasInfix "\n${name}:" ("\n" + secrets);
      description = "Whether secrets.yaml has a top-level entry with this name that this host can decrypt.";
    };
  };
}
