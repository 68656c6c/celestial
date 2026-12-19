{ pkgs, ... }:

let
  # The GTX 970 (GM204) has no NVDEC for H.265, 4:4:4 or 10-bit, and Parsec
  # asks for them anyway, which fails every frame (error 10). H.264 decodes fine.
  parsecClient = pkgs.writeText "parsec-client.json" (
    builtins.toJSON {
      client_decoder_h265.value = 0;
      client_decoder_444.value = 0;
      client_decoder_10bit.value = 0;
    }
  );
in

{
  programs = {
    niri.enable = true;
    noctalia.enable = true;
    virt-manager.enable = true;
  };

  # Parsec rewrites config.json, so merge into it instead of linking it.
  home-manager.users.artesia =
    { config, lib, ... }:
    {
      home.activation.parsecDecoder = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        dir="${config.home.homeDirectory}/.parsec"
        file="$dir/config.json"
        $DRY_RUN_CMD ${pkgs.coreutils}/bin/mkdir -p "$dir"
        if [ -s "$file" ] && live="$(${pkgs.jq}/bin/jq -e 'select(type == "array")' "$file" 2>/dev/null)"; then :; else
          live='["See https://parsec.app/config for documentation and example.", {}]'
        fi
        tmp="$(${pkgs.coreutils}/bin/mktemp)"
        ${pkgs.coreutils}/bin/printf '%s\n' "$live" \
          | ${pkgs.jq}/bin/jq --slurpfile d ${parsecClient} '.[1] = ((.[1] // {}) * $d[0])' > "$tmp"
        $DRY_RUN_CMD ${pkgs.coreutils}/bin/install -m 0644 "$tmp" "$file"
        ${pkgs.coreutils}/bin/rm -f "$tmp"
      '';
    };
}
