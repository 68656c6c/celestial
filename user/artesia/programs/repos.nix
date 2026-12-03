{
  lib,
  pkgs,
  ...
}:

let
  repos = {
    homelab = "https://git.artesia.cloud/artesia.technology/homelab.git";
    homepage = "https://github.com/68656c6c/homepage.git";
  };

  # Only clones what is missing, never touches a checkout that exists
  clone = pkgs.writeShellApplication {
    name = "clone-repos";
    runtimeInputs = [
      pkgs.git
      pkgs.openssh
    ];
    text = ''
      export GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -o BatchMode=yes"
      failed=0
      ${lib.concatStrings (
        lib.mapAttrsToList (name: url: ''
          dir="$HOME/.git/${name}"
          if [ -e "$dir/.git" ]; then
            :
          elif [ -d "$dir" ] && [ -n "$(ls -A "$dir")" ]; then
            echo "${name}: $dir is not empty and not a repository, skipping"
          else
            git clone ${url} "$dir" || failed=1
          fi
        '') repos
      )}
      exit "$failed"
    '';
  };
in
{
  systemd.user.services.clone-repos = {
    Unit = {
      Description = "Clone missing repositories into ~/.git";
      # no network or a locked Bitwarden agent yet: try again
      StartLimitIntervalSec = 0;
    };
    Service = {
      Type = "oneshot";
      Environment = "SSH_AUTH_SOCK=%h/${(import ../lib/session.nix).bitwardenSshAgentSock}";
      ExecStart = lib.getExe clone;
      Restart = "on-failure";
      RestartSec = 300;
    };
    Install.WantedBy = [ "default.target" ];
  };
}
