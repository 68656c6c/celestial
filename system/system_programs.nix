{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  session = import ../user/artesia/lib/session.nix;
  # The whole Marketplace: the newest release of each that runs on this VS Code
  marketplace =
    (pkgs.nix-vscode-extensions.forVSCodeVersion config.programs.vscode.package.version)
    .vscode-marketplace-release;
  umbriel = inputs.umbriel.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
{
  programs = {
    # GSettings backed by dconf for every GTK app (color scheme, squeekboard's
    # visibility key); without it settings land in a memory backend and vanish
    dconf.enable = true;
    # Not for a bash that nushell or nix-shell started: /etc/bashrc runs before
    # the rcfile of nix develop, and replacing the shell there loses its environment.
    bash.interactiveShellInit = ''
      if ! [ "$TERM" = "dumb" ] && [ -z "$BASH_EXECUTION_STRING" ] && [ -z "$IN_NIX_SHELL" ] \
        && [ "$(${pkgs.procps}/bin/ps -o comm= -p "$PPID")" != nu ]; then
        exec nu
      fi
    '';
    # Forgejo's built-in ssh server; pinned so a fresh host can clone unattended
    ssh.knownHosts.forgejo = {
      hostNames = [
        "[git.artesia.cloud]:222"
        "[git.cl2.artesia.cloud]:222"
      ];
      publicKey = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQCsVh2AZM80rNw8JiqcdPIl+Ln5cSefXXD6IW9sLWp3y49eCFLyjXvFKVm5/M8+hyskNiyOszdX31qlYqWFY6xF750CezcDhJx1ifQwtwTqar3ArEc7h1j1phy5YDEemM7wlhRuONplBN0Q9H3ebEqhf97cJMbvBuCKyiFmSxDMwkl728R7c7eD8EpsLIUI7gR2OLAdzt283r6ypbXeSdKTdHyh2wh5KIDFNypYCZOu9tPvix/JnhgHUyR8X8Yx05dcOMX2STVs9cRDOfAPi7UuHBTYp9pAtobh9TRxCUt0PKkn6tDizPlN4xmrf4dE7GhRb6goo9bgVdOU2XsI7ZakH42T5ksxQsbHmBS1mALU5Va9Qeg4z6fJWDDtKQA5uWR7avIHYUQU/PmP9bjD5KtFEzK8S4bMONnm392PDU4Xk57Q0iCRz0TthY0bZ3Wj4jI0HkAPNtZ0UUIlVM8zBortG/gCOQfjCfkn1cfvrjWG/I314Pr4iY0EXlP+UJtDsTPsJnbc3c9EDTsZTSB16mS/ne1y4IQigK4eik8eV0cO6OMZPQT2BSIFcOSK9m7actZhKESYVYhJcu7uigOz6bq8au9Ls43+onGVyfgVRC6NuMwJyReWpdqgzEmeePoexqi3CdVF5b3U1vjgXN/jbkWtrlbG9iVho8hOrb//VU+Jpw==";
    };
    # GitHub over 443 (user/artesia/programs/ssh.nix); the key GitHub publishes
    # at api.github.com/meta
    ssh.knownHosts.github = {
      hostNames = [
        "github.com"
        "[ssh.github.com]:443"
      ];
      publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";
    };
    noctalia.recommendedServices.enable = true;
    umbriel = {
      enable = true;
      # ly's session wrapper starts nixos-fake-graphical-session.target for a
      # desktop it doesn't list as systemd-aware, which releases the XDG
      # autostart apps before Umbriel has a display. Umbriel orders
      # graphical-session.target after itself, so mark it aware. Drop when
      # nixpkgs' xsession-wrapper lists Umbriel.
      package = pkgs.symlinkJoin {
        inherit (umbriel) name passthru meta;
        paths = [ umbriel ];
        postBuild = ''
          rm $out/share/wayland-sessions/umbriel.desktop
          sed 's/^DesktopNames=.*/&;X-NIXOS-SYSTEMD-AWARE/' \
            ${umbriel}/share/wayland-sessions/umbriel.desktop \
            >$out/share/wayland-sessions/umbriel.desktop
        '';
      };
    };
    luciole.enable = true;
    sway = {
      wrapperFeatures.gtk = true;
      extraSessionCommands = lib.concatStrings (
        lib.mapAttrsToList (name: value: "export ${name}=${toString value}\n") session.wayland
      );
    };
    gpu-screen-recorder.enable = true;
    kdeconnect.enable = true;
    # types the clipboard as keystrokes, into windows that take no paste
    ydotool.enable = true;
    # Claude Desktop downloads its own Claude Code into ~/.config/Claude and
    # runs it; a binary built for generic Linux needs a dynamic loader at the
    # usual path, which nix-ld provides
    nix-ld.enable = true;
    vscode = {
      enable = true;
      # By Marketplace id, lowercase
      extensions =
        with marketplace;
        [
          jnoortheen.nix-ide
          ms-azuretools.vscode-docker
          eamodio.gitlens
          tamasfe.even-better-toml
          ms-python.python
          vscode-icons-team.vscode-icons
          thenuprojectcontributors.vscode-nushell-lang
          mads-hartmann.bash-ide-vscode
          rogalmic.bash-debug
          redhat.ansible
          redhat.vscode-yaml # ansible depends on it
          hashicorp.terraform
          esbenp.prettier-vscode
          ms-vscode.powershell
          bmuskalla.vscode-tldr
          coder.coder-remote
        ]
        # coder connects through it; the Marketplace has no release for this VS Code
        ++ [ pkgs.vscode-extensions.ms-vscode-remote.remote-ssh ];
    };
  };
}
