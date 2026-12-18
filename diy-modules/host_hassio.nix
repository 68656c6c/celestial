{
  config,
  lib,
  ...
}:

let
  # Home Assistant long-lived token for noctalia's hassio plugin, written into
  # its settings at activation (programs/noctalia.nix)
  enabled = config.host.secrets.has "hassio_token";
in

lib.mkIf enabled {
  sops.secrets.hassio_token = {
    sopsFile = ../secrets/secrets.yaml;
    owner = "artesia";
  };
}
