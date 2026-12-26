{
  config,
  lib,
  pkgs,
  ...
}:

let
  caches = lib.importJSON ../caches.json;
in

{

  sops = {
    age.keyFile = "/var/lib/sops-nix/key";
    # Login password, so an unattended install boots into a usable machine
    secrets.artesia-password = lib.mkIf config.host.secrets.readable {
      sopsFile = ../secrets/secrets.yaml;
      neededForUsers = true;
    };
  };

  environment.sessionVariables.SOPS_AGE_KEY_CMD = lib.getExe (
    pkgs.writeShellApplication {
      name = "sops-age-key";
      text = ''
        key=${config.sops.age.keyFile}
        if [ -r "$key" ]; then
          exec cat "$key"
        fi
        exec /run/wrappers/bin/sudo cat "$key"
      '';
    }
  );

  boot = {
    loader = {
      efi.canTouchEfiVariables = true;
      systemd-boot.enable = true;
      # a kernel and initrd on the ESP for each generation in the menu
      systemd-boot.configurationLimit = 10;
      systemd-boot.memtest86.enable = true;
    };
  };

  networking = {
    networkmanager = {
      enable = true;
    };
    enableIPv6 = false;
    firewall = {
      enable = true;
    };
  };

  time.timeZone = "Europe/Amsterdam";

  i18n = {
    defaultLocale = "en_US.UTF-8";
    extraLocales = [
      "ja_JP.UTF-8/UTF-8"
      "ar_LB.UTF-8/UTF-8"
      "ar_SA.UTF-8/UTF-8"
      "ar_SY.UTF-8/UTF-8"
    ];
    extraLocaleSettings = {
      LC_ADDRESS = "nl_NL.UTF-8";
      LC_IDENTIFICATION = "nl_NL.UTF-8";
      LC_MEASUREMENT = "nl_NL.UTF-8";
      LC_MONETARY = "nl_NL.UTF-8";
      LC_NAME = "nl_NL.UTF-8";
      LC_NUMERIC = "nl_NL.UTF-8";
      LC_PAPER = "nl_NL.UTF-8";
      LC_TELEPHONE = "nl_NL.UTF-8";
      LC_TIME = "en_GB.UTF-8";
    };
  };

  fonts.packages = with pkgs; [
    migmix
    atkinson-hyperlegible-next
    font-awesome
    nerd-fonts.jetbrains-mono
    noto-fonts
    amiri
  ];

  environment = {
    shells = [ pkgs.nushell ]; # pkexec requires the user shell to be in /etc/shells
    # KDE Connect finds no app to open files with otherwise. Copied out, a link
    # would pull all of Plasma into the closure.
    etc."xdg/menus/applications.menu".source = pkgs.runCommand "applications.menu" { } ''
      cp ${pkgs.kdePackages.plasma-workspace}/etc/xdg/menus/plasma-applications.menu $out
    '';
    pathsToLink = [
      "/share/xdg-desktop-portal"
      "/share/applications"
    ];
  };

  # VS Code claims folders too
  xdg.mime.defaultApplications."inode/directory" = "dev.noctalia.luciole.desktop";

  users.users.artesia = {
    isNormalUser = true;
    description = "artesia";
    # A host whose key cannot read the secrets yet logs in with the password
    # setup-host.sh asked for and stored next to the key.
    hashedPasswordFile =
      if config.host.secrets.readable then
        config.sops.secrets.artesia-password.path
      else
        "/var/lib/sops-nix/password";
    extraGroups = [
      "networkmanager"
      "tss"
      "wheel"
      "ydotool"
    ];
  };

  security = {
    pam.services.login.enable = true;
    rtkit.enable = true;
    polkit.enable = true;
    tpm2.enable = true; # harmless on a machine without a TPM
  };

  qt.enable = true;

  nix = {
    gc = {
      automatic = true;
      dates = "daily";
      options = "--delete-older-than 30d";
    };
    optimise = {
      automatic = true;
      dates = [ "daily" ];
    };
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      substituters = [
        caches.cachix.url
        "${caches.attic.server}/${caches.attic.cache}"
      ];
      trusted-public-keys = [
        caches.cachix.key
        caches.attic.key
      ];
      # a broken cache entry costs a local build, not a failed switch,
      # and an unreachable cache costs seconds, not minutes
      fallback = true;
      connect-timeout = 5;
    };
  };

  # On battery the run is skipped, hence daily. nixpkgs' optimise has it already.
  systemd.services.nix-gc.unitConfig.ConditionACPower = true;
}
