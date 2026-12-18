{ pkgs, ... }:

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
      };
    };
  };
}
