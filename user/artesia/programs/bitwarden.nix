{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Bitwarden's own state keys. stateVersion is the format they were written
  # for (2026.11.0): a newer app migrates the file from there.
  settings = pkgs.writeText "bitwarden-data.json" (
    builtins.toJSON {
      stateVersion = 87;
      global_environment_environment = {
        region = "Self-hosted";
        urls.base = "https://vault.artesia.cloud";
      };
      global_desktopSettings_runInBackground = true;
      # Bitwarden writes its own ~/.config/autostart entry from this
      global_desktopSettings_openAtLogin = true;
      global_desktopSettings_hardwareAcceleration = true;
      global_desktopSettings_sshAgentEnabled = true;
      global_vaultAppearance_copyButtons = "quick";
    }
  );
  dir = "${config.xdg.configHome}/Bitwarden";
in
{
  # First start only: the same file later holds the login and whatever is
  # changed in the app, so an existing one is never touched.
  home.activation.bitwardenSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ ! -e "${dir}/data.json" ]; then
      $DRY_RUN_CMD ${pkgs.coreutils}/bin/install -d -m 0700 "${dir}"
      $DRY_RUN_CMD ${pkgs.coreutils}/bin/install -m 0600 ${settings} "${dir}/data.json"
    fi
  '';
}
