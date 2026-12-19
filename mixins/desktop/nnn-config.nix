# Turns `nnn-settings` into the variables nnn reads, for the session's
# environment. They are, with the name in `man nnn`:
#   options      NNN_OPTS: letters, the same as the command's flags
#   trash        NNN_TRASH: true, deleting moves to the trash
#   bookmarks    NNN_BMS: `b`, then the letter. { d = "~/Documents"; }
#   plugins      NNN_PLUG: `;`, then the letter. { p = "-preview-tui"; }
#   colors       NNN_COLORS
#   file-colors  NNN_FCOLORS
{ lib }:
nnn-settings:

let
  # nnn itself reads ~ in a bookmark as your home
  by-letter = attrs:
    lib.concatStringsSep ";" (lib.mapAttrsToList (letter: v: "${letter}:${v}") attrs);

  variables = {
    options = v: { NNN_OPTS = v; };
    trash = v: { NNN_TRASH = if v then "1" else ""; };
    bookmarks = v: { NNN_BMS = by-letter v; };
    plugins = v: { NNN_PLUG = by-letter v; };
    colors = v: { NNN_COLORS = v; };
    file-colors = v: { NNN_FCOLORS = v; };
  };

  unknown = lib.subtractLists (lib.attrNames variables) (lib.attrNames nnn-settings);
in
assert unknown == [ ] || throw "nnn-settings: unknown attribute(s) ${toString unknown}; it has ${toString (lib.attrNames variables)}";
lib.concatMapAttrs (name: v: variables.${name} v) nnn-settings
