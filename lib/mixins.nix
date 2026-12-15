# mixins/foo.nix or mixins/foo/default.nix becomes `mixins.foo`. Each keeps
# its name, for `has-mixin`.
dir:

let
  entries = builtins.readDir dir;
  name-of = file:
    if entries.${file} == "directory" then
      (if builtins.pathExists (dir + "/${file}/default.nix") then file else null)
    else
      let m = builtins.match "(.*)\\.nix" file; in if m == null then null else builtins.head m;
  files = builtins.filter (file: name-of file != null) (builtins.attrNames entries);
in
builtins.listToAttrs (map
  (file: {
    name = name-of file;
    value = {
      mixin-name = name-of file;
      mixin = import (dir + "/${file}");
    };
  })
  files)
