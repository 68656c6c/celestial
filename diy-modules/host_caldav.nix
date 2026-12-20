{
  config,
  lib,
  ...
}:

let
  # CalDAV password for noctalia's calendar account, read by noctalia from
  # this file (programs/noctalia.nix)
  enabled = config.host.secrets.has "caldav_password";
in

lib.mkIf enabled {
  sops.secrets.caldav_password = {
    sopsFile = ../secrets/secrets.yaml;
    owner = "artesia";
  };
}
