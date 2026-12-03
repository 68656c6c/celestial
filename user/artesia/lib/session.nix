# Session environment shared by the compositor configs, the shells and the
# NixOS session variables.
{
  # Every compositor sets these. NIXOS_OZONE_WL stays an integer, as
  # home.sessionVariables has it, so nushell keeps writing it unquoted.
  wayland = {
    NIXOS_OZONE_WL = 1;
    QT_QPA_PLATFORM = "wayland";
    QT_QPA_PLATFORMTHEME = "qt6ct";
  };

  # Relative to home: "$HOME/..." for the session, "%h/..." for systemd units
  bitwardenSshAgentSock = ".bitwarden-ssh-agent.sock";
}
