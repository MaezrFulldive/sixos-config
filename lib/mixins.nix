# The mixins in mixins/, by name: mixins/foo.nix and mixins/foo/default.nix
# are both `mixins.foo` in a host file.  Each one carries its name, so that
# mixins can ask which others a host uses (`has-mixin`, lib/make-host.nix).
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
