{
  config,
  lib,
  pkgs,
  osConfig,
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

  # Stored per account, so it needs the account's id (host_bitwarden.nix)
  accountId = osConfig.sops.secrets.bitwarden_account_id.path or null;
  rememberUntilLock = ''."user_\($id | rtrimstr("\n"))_desktopSettings_sshAgentRememberAuthorizations" = "rememberUntilLock"'';

  seed = pkgs.writeShellScript "bitwarden-seed" ''
    set -eu
    export PATH=${
      lib.makeBinPath [
        pkgs.coreutils
        pkgs.jq
      ]
    }
    umask 077
    mkdir -p "${dir}"
    cp --no-preserve=mode ${settings} "${dir}/data.json.new"
    ${lib.optionalString (accountId != null) ''
      if [ -s ${accountId} ]; then
        jq --rawfile id ${accountId} '${rememberUntilLock}' ${settings} > "${dir}/data.json.new"
      fi
    ''}
    mv "${dir}/data.json.new" "${dir}/data.json"
  '';
in
{
  # First start only: the same file later holds the login and whatever is
  # changed in the app, so an existing one is never touched.
  home.activation.bitwardenSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ ! -e "${dir}/data.json" ]; then
      $DRY_RUN_CMD ${seed}
    fi
  '';
}
