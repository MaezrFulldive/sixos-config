# The profiles in profiles/, by name: profiles/laptop.nix is
# `profiles.laptop` in a host file.  A profile is a list of mixins that
# several machines share (docs/mixins.md):
#
#   # profiles/laptop.nix
#   { mixins, profiles }:
#   profiles.common ++ (with mixins; [ desktop firefox ])
#
# A profile may build on another one, as above.
mixins: dir:

let
  files = builtins.filter (f: builtins.match ".*\\.nix" f != null)
    (builtins.attrNames (builtins.readDir dir));
  profiles = builtins.listToAttrs (map
    (file: {
      name = builtins.head (builtins.match "(.*)\\.nix" file);
      value = import (dir + "/${file}") { inherit mixins profiles; };
    })
    files);
in
profiles
