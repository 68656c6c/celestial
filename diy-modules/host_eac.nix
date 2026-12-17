{
  config,
  lib,
  pkgs,
  extendModules,
  ...
}:

# Easy Anti-Cheat Linux v2 lets a game start only on a boot it can verify:
# Secure Boot with a kernel signed by a key Epic trusts, measured into the
# TPM, lockdown, signed modules only, IOMMU on, kexec off. CachyOS ships such
# a kernel, its NVIDIA modules and a systemd-boot, all signed with its EAC CA.
#
# This host's own system stays as it is. Next to it, the same configuration on
# CachyOS's kernel gets an entry of its own on the ESP, started only through
# CachyOS's signed systemd-boot from its own firmware entry, first in the
# boot order for one boot: `reboot-eac`.

let
  cfg = config.host.eac;
  outer = config;
  packages = pkgs.cachyosKernels;
  kernelPackages = packages.linuxPackages-cachyos-eac;
  esp = config.boot.loader.efi.efiSysMountPoint;
  label = "NixOS EAC";
  entry = "cachyos-eac.conf";

  # EAC reads these off the measured command line (CachyOS's PKGBUILD)
  eacParams = [
    "lockdown=integrity"
    "lsm=landlock,lockdown,yama,integrity,bpf"
    "iommu.passthrough=0"
    "intel_iommu=on"
    "module.sig_enforce=1"
    "sysctl.kernel.kexec_load_disabled=1"
  ];

  # This board passes over BootNext for an entry outside BootOrder (Windows'
  # entry, inside it, works), so reboot-eac puts the EAC entry first in the
  # order instead, and every boot, either system, takes it out again.
  bootOrder = pkgs.writeShellApplication {
    name = "eac-boot-order";
    runtimeInputs = with pkgs; [
      efibootmgr
      gawk
      gnused
      coreutils
    ];
    text = ''
      # whole, not piped into sed: an early hang-up would fail the pipe
      entries="$(efibootmgr)"
      n="$(sed -n 's/^Boot\([0-9A-F]\{4\}\)\*\{0,1\} ${label}\b.*/\1/p' <<<"$entries" | head -1)"
      [ -n "$n" ] || { echo "no \"${label}\" firmware entry" >&2; exit 1; }
      order="$(sed -n 's/^BootOrder: //p' <<<"$entries")"
      rest="$(tr ',' '\n' <<<"$order" | awk -v n="$n" 'NF && $0 != n' | paste -sd,)"
      case "''${1:-}" in
        first) new="$n''${rest:+,$rest}" ;;
        *) new="$rest" ;;
      esac
      [ -z "$new" ] || [ "$new" = "$order" ] || efibootmgr -q -o "$new"
    '';
  };

  eac =
    (extendModules {
      modules = [
        (
          { config, ... }:
          {
            host.eac.inside = true;
            system.nixos.tags = [ "eac" ];
            boot.kernelPackages = lib.mkForce kernelPackages;
            boot.kernelParams = lib.mkForce (
              lib.filter (p: !lib.hasPrefix "lsm=" p) outer.boot.kernelParams ++ eacParams
            );
            boot.kernel.sysctl."kernel.kexec_load_disabled" = 1;
            systemd.services.eac-boot-order = {
              description = "The EAC entry out of the firmware's boot order again";
              wantedBy = [ "multi-user.target" ];
              serviceConfig = {
                Type = "oneshot";
                ExecStart = lib.getExe bootOrder;
              };
            };
            assertions = [
              {
                # under module.sig_enforce only CachyOS's signed modules load
                assertion = lib.all (
                  p: lib.hasPrefix "linux-cachyos-eac-" (p.pname or "")
                ) config.boot.extraModulePackages;
                message = "host.eac: boot.extraModulePackages may only hold CachyOS's signed modules, not ${
                  lib.concatMapStringsSep ", " (p: p.name) config.boot.extraModulePackages
                }";
              }
            ];
          }
        )
      ];
    }).config;

  # When the EAC system does not evaluate (CachyOS's NVIDIA module and
  # nixpkgs' driver apart, most likely), this host still does: the EAC entry
  # stays at the last one installed until they match again.
  evaluates = (builtins.tryEval eac.system.build.toplevel.drvPath).success;
  toplevel = eac.system.build.toplevel;

  # Both refer to the EAC system, so they are glue: built on io, where it is
  # assembled. A real build here would have CI fetch its whole closure.
  glue =
    drv:
    drv.overrideAttrs {
      preferLocalBuild = true;
      allowSubstitutes = false;
    };

  install = glue (
    pkgs.writeShellApplication {
      name = "eac-boot-install";
      runtimeInputs = with pkgs; [
        coreutils
        efibootmgr
        findutils
        gnugrep
        util-linux
      ];
      text = ''
        dest=${esp}/EFI/cachyos-eac
        mkdir -p "$dest" ${esp}/loader/entries

        # never signed again here: CachyOS's signature is the point
        cmp -s ${packages.systemd-boot-cachyos-signed}/systemd-bootx64.efi "$dest/systemd-bootx64.efi" \
          || install -m 0644 ${packages.systemd-boot-cachyos-signed}/systemd-bootx64.efi "$dest/systemd-bootx64.efi"
      ''
      + lib.optionalString evaluates ''
        kernel="$(basename "$(dirname "$(readlink -f ${toplevel}/kernel)")").efi"
        initrd="$(basename "$(dirname "$(readlink -f ${toplevel}/initrd)")")"
        [ -e "$dest/$kernel" ] || install -m 0644 ${toplevel}/kernel "$dest/$kernel"
        [ -e "$dest/$initrd" ] || install -m 0644 ${toplevel}/initrd "$dest/$initrd"
        cat > "$dest/entry.tmp" <<EOF
        title ${label} (reboot-eac)
        version ${eac.system.nixos.label}
        sort-key zz-eac
        linux /EFI/cachyos-eac/$kernel
        initrd /EFI/cachyos-eac/$initrd
        options init=${toplevel}/init $(cat ${toplevel}/kernel-params)
        EOF
        mv "$dest/entry.tmp" ${esp}/loader/entries/${entry}
        find "$dest" -maxdepth 1 -type f ! -name systemd-bootx64.efi ! -name "$kernel" ! -name "$initrd" -delete
        # the entry boots this system: it outlives the generation it came with
        ln -sfn ${toplevel} /nix/var/nix/gcroots/eac-system
      ''
      + ''
        # whole, not piped into grep -q: an early hang-up would fail the pipe
        entries="$(efibootmgr)"
        if ! grep -q "^Boot[0-9A-F]\{4\}\*\? ${label}\b" <<<"$entries"; then
          # vfat: under an automount findmnt also lists the autofs entry
          part="$(readlink -f "$(findmnt -no SOURCE -t vfat ${esp})")"
          disk="/dev/$(lsblk -no PKNAME "$part")"
          # -C: not in BootOrder until reboot-eac puts it there
          efibootmgr -q -C -d "$disk" -p "$(cat "/sys/class/block/$(basename "$part")/partition")" \
            -L "${label}" -l '\EFI\cachyos-eac\systemd-bootx64.efi'
          echo "firmware entry \"${label}\" created"
        fi
        ${lib.getExe bootOrder}
      '';
    }
  );

  rebootEac = glue (
    pkgs.writeShellApplication {
      name = "boot-eac-next";
      runtimeInputs = with pkgs; [
        config.systemd.package
        efibootmgr
        gnused
        coreutils
      ];
      text = ''
        ${lib.getExe install}
        [ -e ${esp}/loader/entries/${entry} ] || { echo "no EAC entry on the ESP" >&2; exit 1; }
        # CachyOS's systemd-boot reads the same loader.conf: this picks its entry
        bootctl set-oneshot ${entry}
        ${lib.getExe bootOrder} first
      '';
    }
  );
in

{
  options.host.eac = {
    enable = lib.mkEnableOption "a second boot entry for games behind Easy Anti-Cheat Linux v2: this system on CachyOS's signed EAC kernel, started through CachyOS's signed systemd-boot with `reboot-eac`. Needs host.secureboot, a TPM 2.0 and the IOMMU on in the firmware";

    inside = lib.mkOption {
      type = lib.types.bool;
      default = false;
      internal = true;
      description = "Set in the EAC system itself, which installs nothing.";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf (cfg.enable && !cfg.inside) {
      host.secureboot.extraDbCerts.cachyos-eac = "${packages.cachyos-eac-signing-key}/cachyos-eac-ca.der";

      assertions = [
        {
          assertion = config.host.secureboot.enable;
          message = "host.eac needs host.secureboot: EAC wants Secure Boot on, with the CachyOS EAC CA in db";
        }
      ];
      warnings =
        lib.optional (!evaluates)
          "host.eac: the EAC system does not evaluate (CachyOS's NVIDIA module and nixpkgs' driver apart?); the EAC boot entry stays as it was. nix eval .#nixosConfigurations.${config.networking.hostName}.config.system.build.eac.toplevel says why";

      system.build.eac = eac.system.build;

      # At every boot, so the EAC entry follows the generation that runs
      systemd.services.eac-boot = {
        description = "CachyOS's signed systemd-boot and the EAC entry on the ESP";
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = lib.getExe install;
        };
      };

      systemd.services.reboot-eac = {
        description = "Reboot into the EAC entry, once";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe rebootEac;
          ExecStartPost = "${lib.getExe' config.systemd.package "systemctl"} reboot --no-block";
        };
      };
      environment.systemPackages = [
        (pkgs.writeShellScriptBin "reboot-eac" ''
          exec systemctl start reboot-eac.service
        '')
      ];
      security.polkit.extraConfig = ''
        polkit.addRule(function (action, subject) {
          if (action.id == "org.freedesktop.systemd1.manage-units"
              && action.lookup("unit") == "reboot-eac.service"
              && action.lookup("verb") == "start"
              && subject.isInGroup("wheel")) {
            return polkit.Result.YES;
          }
        });
      '';
    })

    # Epic's EAC service is installed by the game, from Epic's own binaries
    (lib.mkIf cfg.enable {
      services.epic-eac.enable = true;
    })
  ];
}
