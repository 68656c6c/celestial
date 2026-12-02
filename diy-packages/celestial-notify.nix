{
  writeShellApplication,
  coreutils,
  libnotify,
  util-linux,
}:

# Tells every logged-in user. Fails when nobody was there to be told.
writeShellApplication {
  name = "celestial-notify";
  runtimeInputs = [
    coreutils
    libnotify
    util-linux
  ];
  text = ''
    sent=1
    for bus in /run/user/*/bus; do
      [ -e "$bus" ] || continue
      uid="''${bus#/run/user/}"
      uid="''${uid%/bus}"
      [ "$uid" -ge 1000 ] || continue
      if runuser -u "$(id -nu "$uid")" -- env "DBUS_SESSION_BUS_ADDRESS=unix:path=$bus" \
        notify-send -a celestial "$1" "$2"; then
        sent=0
      fi
    done
    exit "$sent"
  '';
}
