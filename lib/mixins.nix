# mixins/foo.nix or mixins/foo/default.nix becomes `mixins.foo`. Each keeps
# its name, for `has-mixin`.
# `mixins.dotfile` is the exception, a function: `(dotfile "foot" "live")` says
# what happens to foot's config files (mixins/dotfiles.nix).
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
{
  dotfile = program: mode:
    if builtins.elem mode [ "untracked" "locked" "live" ] then {
      mixin-name = "dotfile-${program}";
      mixin = _: { };
      dotfile-modes.${program} = mode;
    }
    else throw "dotfile \"${program}\": the mode is \"untracked\", \"locked\" or \"live\", not \"${mode}\"";
}
// builtins.listToAttrs (map
  (file: {
    name = name-of file;
    value = {
      mixin-name = name-of file;
      mixin = import (dir + "/${file}");
    };
  })
  files)
