{ ... }:

{
  xdg.configFile."git/allowed_signers".text = ''
    git.tlnxs@dralias.com namespaces="git" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJ2pbnWqUAWbX+354ZDWWxKnR61RI/BaRpnkeevv1wEL
  '';

  programs.gh = {
    enable = true;
    # `gh repo clone` lands on ssh, like the keys
    settings.git_protocol = "ssh";
  };

  programs.git = {
    enable = true;
    # only here: a pull in ~/.dotfiles lands on top of what CI and the other
    # machines pushed, with local edits carried over
    includes = [
      {
        condition = "gitdir:~/.dotfiles/";
        contents = {
          pull.rebase = true;
          rebase.autoStash = true;
        };
      }
    ];
    settings = {
      init = {
        defaultBranch = "main";
      };
      alias = {
        a = "add -A"; # `add *` leaves out dotfiles and deletions
        c = "commit -m";
        pl = "pull";
        ph = "push";
      };
      # Clones over https (the installer's ~/.dotfiles, anything pasted from a
      # browser) fetch without a login and push over ssh, where the key is.
      url."git@github.com:".pushInsteadOf = "https://github.com/";
      # Forgejo repos are private: https would ask for a login on every fetch
      url."git@git.artesia.cloud:".insteadOf = "https://git.artesia.cloud/";
      gpg.format = "ssh";
      gpg.ssh.allowedSignersFile = "~/.config/git/allowed_signers";
      commit.gpgsign = true;
      user = {
        signingkey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJ2pbnWqUAWbX+354ZDWWxKnR61RI/BaRpnkeevv1wEL";
        name = "68656c6c";
        email = "git.tlnxs@dralias.com";
      };
    };
  };
}
