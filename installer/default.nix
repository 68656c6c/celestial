# Bootable installer image. Boots, clones this repo, picks the host by DMI
# product name (or creates one), wipes the internal disk with disko and
# installs. See installer/install.sh for the steps.
{
  config,
  lib,
  pkgs,
  inputs,
  modulesPath,
  ...
}:

let
  cfg = config.celestial.installer;
  system = pkgs.stdenv.hostPlatform.system;
  caches = lib.importJSON ../caches.json;

  install = pkgs.writeShellApplication {
    name = "celestial-install";
    runtimeInputs = with pkgs; [
      age
      coreutils
      curl
      deadnix
      gawk
      git
      gnugrep
      gnused
      jq
      mkpasswd
      nixfmt
      sbctl
      cryptsetup
      findutils
      util-linux
      inputs.disko.packages.${system}.disko
    ];
    text = builtins.readFile ./install.sh;
  };
in

{
  imports = [ "${modulesPath}/installer/cd-dvd/installation-cd-minimal.nix" ];

  options.celestial.installer.repo = lib.mkOption {
    type = lib.types.str;
    default = "https://github.com/68656c6c/celestial.git";
    description = "Where the installer clones the configuration from.";
  };

  config = {
    image.baseName = lib.mkForce "celestial-installer";
    isoImage.volumeID = "CELESTIAL_INSTALL";
    isoImage.squashfsCompression = "zstd -Xcompression-level 6";
    boot.supportedFilesystems.zfs = lib.mkForce false;

    environment.systemPackages = [
      install
      pkgs.age
      pkgs.git
      pkgs.jq
      inputs.disko.packages.${system}.disko
    ];

    nix.settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      # nixos-install reads this file, not the target's settings, so the
      # CachyOS kernel for io has to be reachable from here too.
      substituters = [
        caches.cachix.url
        "${caches.attic.server}/${caches.attic.cache}"
        caches.nyx.url
      ];
      trusted-public-keys = [
        caches.attic.key
        caches.cachix.key
        caches.nyx.key
      ];
      # a cache that is down or wants a token costs seconds, not the install
      fallback = true;
      connect-timeout = 5;
    };

    # Runs on tty1 instead of the login prompt. Fails over to a shell, where
    # `celestial-install <repo url>` starts it again.
    systemd.services.celestial-install = {
      description = "NixOS install";
      wantedBy = [ "multi-user.target" ];
      after = [ "NetworkManager.service" ];
      conflicts = [ "getty@tty1.service" ];
      unitConfig.OnFailure = "getty@tty1.service";
      # nix, nixos-install, nixos-generate-config, nmtui, systemctl
      path = [ "/run/current-system/sw" ];
      environment.HOME = "/root";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${lib.getExe install} ${cfg.repo}";
        StandardInput = "tty-force";
        StandardOutput = "tty";
        StandardError = "tty";
        TTYPath = "/dev/tty1";
        TTYReset = true;
        TTYVHangup = true;
      };
    };

    system.stateVersion = "26.05";
  };
}
