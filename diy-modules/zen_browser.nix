{ pkgs, ... }:

let
  dictionaries = pkgs.symlinkJoin {
    name = "zen-dictionaries";
    paths = with pkgs.hunspellDicts; [
      en_GB-ise
      nl_NL
    ];
  };
in
{
  environment.systemPackages = [ pkgs.diy.zen-browser ];

  # Zen takes system policies from /etc/<app name>/policies, and a file there
  # replaces the AppImage's own distribution/policies.json, so its update
  # switches are repeated here.
  environment.etc."zen/policies/policies.json".text = builtins.toJSON {
    policies = {
      DisableAppUpdate = true;
      AppAutoUpdate = false;
      ManualAppUpdateOnly = true;
      BackgroundAppUpdate = false;
      # Fallback keeps plain DNS when the lab resolver is out of reach
      DNSOverHTTPS = {
        Enabled = true;
        ProviderURL = "https://dns.cl2.artesia.cloud/dns-query";
        Fallback = true;
        # Away from home these names come from Pangolin or the tailnet
        ExcludedDomains = [ "artesia.cloud" ];
      };
      Preferences = {
        "spellchecker.dictionary_path" = {
          Value = "${dictionaries}/share/hunspell";
          Status = "default";
        };
        # Zen ignores this one unless it is set as a user value
        "spellchecker.dictionary" = {
          Value = "en-GB,nl-NL";
          Status = "user";
        };
      };
    };
  };
}
