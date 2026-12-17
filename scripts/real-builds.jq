# Reads `nix derivation show`, prints the derivations that are real builds.
# The rest is the glue that assembles a system (units, etc, system-path,
# home-manager's files): preferLocalBuild or allowSubstitutes = false, never
# taken from a cache, built where it is used. Each host builds its own glue,
# CI builds and caches everything else.
(.derivations // .)
| to_entries[]
| (.value.structuredAttrs // .value.env) as $a
| select(($a.preferLocalBuild // "") | tostring | IN("1", "true") | not)
| select(($a.allowSubstitutes // true) | tostring | IN("", "false") | not)
| "/nix/store/\(.key | ltrimstr("/nix/store/"))"
