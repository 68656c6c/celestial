{
  config,
  lib,
  ...
}:

let
  # On once secrets.yaml has a `github_token` entry this host can decrypt: a
  # fine-grained token, or the one `gh auth token` prints on a logged-in host.
  # gh reads GH_TOKEN and never writes it anywhere, so no login per host.
  secrets = builtins.readFile ../secrets/secrets.yaml;
  hostKey = builtins.match ".*&host_${config.networking.hostName} (age1[a-z0-9]+).*" (
    builtins.readFile ../.sops.yaml
  );
  enabled =
    lib.hasInfix "\ngithub_token:" secrets
    && hostKey != null
    && lib.hasInfix (lib.head hostKey) secrets;
in

lib.mkIf enabled {
  sops.secrets.github_token = {
    sopsFile = ../secrets/secrets.yaml;
    owner = "artesia";
  };

  # nushell picks it up at start (programs/nushell.nix)
  environment.variables.GH_TOKEN_FILE = config.sops.secrets.github_token.path;
}
