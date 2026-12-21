{ lib, pkgs, ... }:

let
  session = import ../user/artesia/lib/session.nix;
in
{
  services = {
    # Luciole's trash and remote folders
    gvfs.enable = true;
    # sched_ext scheduler tuned for desktop latency, and automatic nice/ionice
    # for the usual suspects (compilers, steam, browsers) so the compositor wins
    scx-loader = {
      enable = true;
      config.default_sched = "scx_lavd";
    };
    ananicy = {
      enable = true;
      package = pkgs.ananicy-cpp;
      rulesProvider = pkgs.ananicy-rules-cachyos;
    };
    blueman.enable = true;
    # Luciole lists, mounts and unlocks drives through it; only fwupd pulled it
    # in, on aphrodite
    udisks2.enable = true;
    displayManager = {
      ly = {
        enable = true;
        settings = {
          animation = "colormix";
          animation_frame_delay = 20;
          colormix_col1 = "0x00C8102E";
          colormix_col2 = "0x00FF5A36";
          colormix_col3 = "0x20000000";
          bg = "0x20000000";
          fg = "0x00FFE4E1";
          border_fg = "0x00E0303A";
          error_fg = "0x01FFB347";
          bigclock = "en";
          clock = "%a %d %b";
          hide_version_string = true;
          clear_password = true;
        };
      };
    };
    gnome.gnome-keyring.enable = true;
    # the keys live in Bitwarden; this agent would claim SSH_AUTH_SOCK
    gnome.gcr-ssh-agent.enable = false;
    flatpak.enable = true;
    # Daemon up on every host, never connected on its own: `tailscale up` is a manual step
    tailscale = {
      enable = true;
      openFirewall = true;
      useRoutingFeatures = "client";
      permitCertUid = "artesia";
      extraSetFlags = [
        "--operator=artesia"
        "--ssh"
      ];
    };
    # Daemon and app on every host; signing in and connecting stay per machine
    mullvad-vpn = {
      enable = true;
      gui.enable = true;
    };
    # Mullvad, Tailscale MagicDNS and Pangolin's DNS proxy all expect it.
    # DNS comes only from the links: DHCP at home, Tailscale or Pangolin away.
    # Empty FallbackDNS drops systemd's built-in public resolvers.
    # Opportunistic DoT: TLS where the link's server offers it, plain otherwise.
    resolved = {
      enable = true;
      settings.Resolve = {
        FallbackDNS = [ ];
        DNSOverTLS = "opportunistic";
      };
    };
    pipewire = {
      enable = true;
      alsa.enable = true;
      pulse.enable = true;
    };
  };

  # Session-wide, so launcher-started apps and git signing reach the keys too
  # /etc is a mutable overlay: a plain resolv.conf once written into its upper
  # layer (by a VPN's fallback, say) hides the managed stub link for good. L+
  # puts the link back on every boot and switch, so apps keep asking resolved.
  systemd.tmpfiles.settings.resolved-stub."/etc/resolv.conf"."L+".argument =
    "/run/systemd/resolve/stub-resolv.conf";

  environment.sessionVariables.SSH_AUTH_SOCK = "$HOME/${session.bitwardenSshAgentSock}";

  # Flatpak asserts on portals. The compositors bring their own; this keeps a
  # host that has not picked one yet evaluating.
  xdg.portal = {
    enable = true;
    extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
    config.common.default = lib.mkDefault [ "gtk" ];
  };
}
