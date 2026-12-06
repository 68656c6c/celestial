{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  caches = lib.importJSON ../../../caches.json;
in

{
  networking.hostName = "io";
  # io takes its DNS from DHCP
  networking.nameservers = [ ];
  host.disk.layout = "ext4";
  host.gpu = "nvidia";
  host.fastboot.enable = true;
  host.upgrade.enable = true;
  host.gaming.enable = true;
  # The CachyOS EAC CA: its signed systemd-boot and kernel boot the EAC entry
  host.secureboot = {
    enable = true;
    extraDbCerts.cachyos-eac = "${pkgs.cachyosKernels.cachyos-eac-signing-key}/cachyos-eac-ca.der";
  };

  # CachyOS LTS kernel (BORE, sched_ext), prebuilt by Chaotic Nyx. The nvidia
  # 580 modules are built against it locally, the cache only has the current
  # nvidia branch.
  boot.kernelPackages =
    inputs.chaotic.unrestrictedPackages.${pkgs.stdenv.hostPlatform.system}.linuxPackages_cachyos-lts;
  boot.kernelParams = [ "overlay.index=off" ];
  # after our own caches, before cache.nixos.org
  nix.settings = {
    substituters = lib.mkOrder 1400 [ caches.nyx.url ];
    trusted-public-keys = lib.mkOrder 1400 [ caches.nyx.key ];
  };
  host.monitors = [
    {
      output = "HDMI-A-1";
      width = 1920;
      height = 1080;
      x = 0;
      y = 0;
    }
    {
      output = "DP-1";
      width = 2560;
      height = 1440;
      refresh = 143.973;
      x = 1920;
      y = 0;
    }
    {
      output = "DVI-I-1";
      width = 1920;
      height = 1200;
      x = 4480;
      y = 0;
    }
  ];

  hardware.nvidia = {
    open = false;
    package = config.boot.kernelPackages.nvidiaPackages.legacy_580;
  };

  # keep wayland compositors from hoarding vram on the 4gb card (niri wiki)
  environment.etc."nvidia/nvidia-application-profiles-rc.d/50-limit-free-buffer-pool-in-wayland-compositors.json".text =
    builtins.toJSON {
      rules = [
        {
          pattern = {
            feature = "procname";
            matches = "niri";
          };
          profile = "Limit Free Buffer Pool On Wayland Compositors";
        }
      ];
      profiles = [
        {
          name = "Limit Free Buffer Pool On Wayland Compositors";
          settings = [
            {
              key = "GLVidHeapReuseRatio";
              value = 0;
            }
          ];
        }
      ];
    };

  virtualisation.libvirtd = {
    enable = true;
    qemu.swtpm.enable = true;
  };
  users.users.artesia.extraGroups = [ "libvirtd" ];

  # Release this machine was first installed with. Leave it alone.
  system.stateVersion = "25.05";
  home-manager.users.artesia.home.stateVersion = "25.05";
}
