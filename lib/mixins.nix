# mixins/foo.nix or mixins/foo/default.nix becomes `mixins.foo`. Each keeps
# its name, for `has-mixin`.
# Two are functions instead:
#   (dotfile "foot" "live")   what happens to foot's config files (mixins/dotfiles.nix)
#   (package "firefox")       one program from nixpkgs, or from lib/sources.nix's
#                             overlay (discord-phoenix, helium). A dotted name
#                             reaches inside: (package "gst_all_1.gstreamer").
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

  package = attr: {
    mixin-name = "package-${attr}";
    package-name = attr;
    mixin = { lib, name, desktop-pkgs, ... }: {
      sw.__input.paths.__append = [
        (lib.attrByPath (lib.splitString "." attr)
          (throw "hosts/${name}.nix: (package \"${attr}\"): nixpkgs has no such package; search.nixos.org has the names")
          desktop-pkgs)
      ];
    };
  };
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
