# profiles/laptop.nix becomes `profiles.laptop`, and so on.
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
