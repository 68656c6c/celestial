{
  config,
  lib,
  ...
}:

let
  # The account's id on the Bitwarden server, for the one starting setting
  # that is stored per account (programs/bitwarden.nix). On a logged-in host:
  # global_account_activeAccountId in ~/.config/Bitwarden/data.json
  enabled = config.host.secrets.has "bitwarden_account_id";
in

lib.mkIf enabled {
  sops.secrets.bitwarden_account_id = {
    sopsFile = ../secrets/secrets.yaml;
    owner = "artesia";
  };
}
