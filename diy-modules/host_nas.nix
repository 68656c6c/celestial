{
  config,
  lib,
  ...
}:

let
  cfg = config.host.nas;
in

{
  options.host.nas = {
    enable = lib.mkEnableOption "the NAS's SMB share, automounted on first access, password from the `nas_smb_password` secret";
    share = lib.mkOption {
      type = lib.types.str;
      default = "//nas.artesia.cloud/SMB";
    };
    mountPoint = lib.mkOption {
      type = lib.types.str;
      default = "/mnt/nas";
    };
    user = lib.mkOption {
      type = lib.types.str;
      default = "artesia";
      description = "SMB login, and owner of the mounted files";
    };
  };

  config = lib.mkIf (cfg.enable && config.host.secrets.has "nas_smb_password") {
    sops.secrets.nas_smb_password.sopsFile = ../secrets/secrets.yaml;

    sops.templates."nas-smb-credentials".content = ''
      username=${cfg.user}
      password=${config.sops.placeholder.nas_smb_password}
    '';

    # Automounted on first access, so boot never waits on the NAS; systemd
    # creates the mount point itself.
    fileSystems.${cfg.mountPoint} = {
      device = cfg.share;
      fsType = "cifs";
      options = [
        "credentials=${config.sops.templates."nas-smb-credentials".path}"
        "uid=${cfg.user}"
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
  };
}
