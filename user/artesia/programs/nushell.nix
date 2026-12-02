{
  config,
  osConfig,
  pkgs,
  ...
}:

let
  session = import ../lib/session.nix;
in
{
  programs.nushell = {
    enable = true;
    shellAliases = {
      la = "eza -la";
      ll = "eza -l";
      l = "eza -l";
      ls = "eza";
      lt = "eza --tree";
      tree = "eza --tree";
    };
    environmentVariables = session.wayland // {
      # nushell does not load home.sessionVariables, so helix.defaultEditor
      # never reaches it and NixOS's EDITOR=nano wins (sops, git, ...)
      EDITOR = "hx";
      VISUAL = "hx";
      # the same values the other shells get, by name: the whole set cannot be
      # taken over, some entries use sh expansions
      inherit (config.home.sessionVariables)
        WLR_NO_HARDWARE_CURSORS
        NH_OS_FLAKE
        XCURSOR_SIZE
        ;
      SSH_AUTH_SOCK = "${config.home.homeDirectory}/${session.bitwardenSshAgentSock}";
      inherit (osConfig.environment.sessionVariables) SOPS_AGE_KEY_CMD;
    };
    settings = {
      show_banner = false;
      buffer_editor = "hx";
      completions = {
        case_sensitive = false;
        quick = true;
        partial = true;
        algorithm = "fuzzy";
      };
      history = {
        file_format = "sqlite";
        max_size = 1000000;
        sync_on_enter = true;
        isolation = false;
      };
    };
    # loaded under another name: a module cannot export a command named after itself
    extraConfig = ''
      use ${pkgs.writeText "celestial.nu" (builtins.readFile ../../../scripts/deploy.nu)} *

      # The system follows main by itself, the checkout does not: a switch
      # from a checkout that is behind would put the machine back on an old main.
      def --wrapped nos [...args] {
        let repo = $"($env.HOME)/.dotfiles"
        let fetched = (git -C $repo fetch --quiet origin main | complete)
        if $fetched.exit_code == 0 {
          let behind = (git -C $repo rev-list --count HEAD..origin/main | into int)
          if $behind > 0 {
            error make --unspanned { msg: $"($repo) is ($behind) commits behind origin/main: git pull first" }
          }
        }
        nh os switch ...$args
      }

      # Types the clipboard into the window that has focus once the wait is over
      def type-clipboard [wait: duration = 2sec] {
        ^type-clipboard ($wait / 1sec)
      }

      def nwhich [flag: string] {
        let result = (which $flag | get path);
        if ($result | is-empty) { $"($flag) not found" } else { $result | first | path expand }
      }
      # Completions for external commands come from fish, aliases expanded first
      # so `ll` completes like eza. Values with spaces or quotes that are real
      # paths get quoted, the way nushell needs them.
      let fish_completer = {|spans|
        ${pkgs.fish}/bin/fish --command $"complete '--do-complete=($spans | str replace --all "'" "\\'" | str join ' ')'"
        | from tsv --flexible --noheaders --no-infer
        | rename value description
        | update value {|row|
          let value = $row.value
          let need_quote = ['\' ',' '[' ']' '(' ')' ' ' '\t' "'" '"' "`"] | any {|c| $c in $value }
          if ($need_quote and ($value | path exists)) {
            let expanded = if ($value starts-with ~) { $value | path expand --no-symlink } else { $value }
            $'"($expanded | str replace --all "\"" "\\\"")"'
          } else { $value }
        }
      }
      $env.config.completions.external = {
        enable: true
        completer: {|spans|
          let alias = scope aliases | where name == $spans.0 | get -o 0.expansion
          let spans = if $alias != null {
            $spans | skip 1 | prepend ($alias | split row ' ' | take 1)
          } else { $spans }
          do $fish_completer $spans
        }
      }

      fortune
    '';
    # the token from sops (diy-modules/host_github.nix), read here because an
    # environment variable cannot carry a file's contents
    extraEnv = ''
      if ($env.GH_TOKEN_FILE? | default "" | path exists) {
        $env.GH_TOKEN = (open --raw $env.GH_TOKEN_FILE | str trim)
      }
    '';
  };
}
