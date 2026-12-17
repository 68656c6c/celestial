{ config, lib, ... }:

# On once secrets.yaml has a `nas_smb_password` entry this host can decrypt.
lib.mkIf (config.host.secrets.has "nas_smb_password") {
  sops.secrets.nas_smb_password.sopsFile = ../../../secrets/secrets.yaml;

  sops.templates."nas-smb-credentials".content = ''
    username=artesia
    password=${config.sops.placeholder.nas_smb_password}
  '';

  # Automounted on first access, so boot never waits on the NAS; systemd
  # creates /mnt/nas itself.
  fileSystems."/mnt/nas" = {
    device = "//nas.artesia.cloud/SMB";
    fsType = "cifs";
    options = [
      "credentials=${config.sops.templates."nas-smb-credentials".path}"
      "uid=artesia"
      "gid=users"
      "noauto"
      "nofail"
      "_netdev"
      "x-systemd.automount"
      "x-systemd.idle-timeout=10min"
      "x-systemd.mount-timeout=15s"
      "x-gvfs-show"
      "x-gvfs-name=NAS"
    ];
  };
}
