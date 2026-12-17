# Turns `nnn-settings` into the variables nnn reads. They are, with the name
# in `man nnn`:
#   options      NNN_OPTS: letters, the same as the command's flags
#   trash        NNN_TRASH: true, deleting moves to the trash
#   bookmarks    NNN_BMS: `b`, then the letter. { d = "~/Documents"; }
#   plugins      NNN_PLUG: `;`, then the letter. { p = "-preview-tui"; }
#   colors       NNN_COLORS
#   file-colors  NNN_FCOLORS
{ lib, writeText }:
nnn-settings:

let
  # "~/x" is in the home of whoever runs it
  path = s:
    if lib.hasPrefix "~/" s then ''"$HOME"/${lib.escapeShellArg (lib.removePrefix "~/" s)}''
    else lib.escapeShellArg s;

  by-letter = value: attrs:
    lib.concatStringsSep "';'" (lib.mapAttrsToList (letter: v: "${letter}:${value v}") attrs);

  variables = {
    options = v: "NNN_OPTS=${lib.escapeShellArg v}";
    trash = v: "NNN_TRASH=${if v then "1" else ""}";
    bookmarks = v: "NNN_BMS=${by-letter path v}";
    plugins = v: "NNN_PLUG=${by-letter lib.escapeShellArg v}";
    colors = v: "NNN_COLORS=${lib.escapeShellArg v}";
    file-colors = v: "NNN_FCOLORS=${lib.escapeShellArg v}";
  };

  unknown = lib.subtractLists (lib.attrNames variables) (lib.attrNames nnn-settings);
in
assert unknown == [ ] || throw "nnn-settings: unknown attribute(s) ${toString unknown}; it has ${toString (lib.attrNames variables)}";
writeText "nnn-config" (lib.concatStrings
  (lib.mapAttrsToList (name: v: "export ${variables.${name} v}\n") nnn-settings))
