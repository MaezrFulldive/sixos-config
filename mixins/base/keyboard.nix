# The console and the desktop have different names for the same keyboard, and
# converting between them is unreliable. So there are two settings, and
# `console-keymap` is guessed from `keyboard-layout` if you leave it out. The
# login screen uses the console's.
{ settings, desktop-pkgs }:

let
  layout = settings.keyboard-layout or "us";
  # "us,ru": the console has one layout, the first
  first = builtins.head (builtins.split "," layout);
  same-name = { gb = "uk"; latam = "la-latin1"; se = "sv-latin1"; jp = "jp106"; br = "br-abnt2"; pt = "pt-latin1"; be = "be-latin1"; };
in
rec {
  inherit layout;
  variant = settings.keyboard-variant or "";
  console = settings.console-keymap or (same-name.${first} or first);
  is-default = console == "us";
  keymap = desktop-pkgs.runCommand "console-keymap-${console}" { nativeBuildInputs = [ desktop-pkgs.kbd ]; } ''
    loadkeys --bkeymap --unicode ${desktop-pkgs.lib.escapeShellArg console} > $out || {
      echo "settings.console-keymap: kbd has no usable keymap called ${console}; see ${desktop-pkgs.kbd}/share/keymaps" >&2
      exit 1
    }
  '';
}
