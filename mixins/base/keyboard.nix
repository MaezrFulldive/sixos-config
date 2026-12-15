# The keyboard layout: the settings, and the console's keymap.
#
# The desktop and the console describe layouts differently and nothing
# translates reliably between them (ckbcomp's output makes loadkeys fail for
# every layout with a third level), so there are two names:
# `keyboard-layout` is xkb's ("de"), `console-keymap` is kbd's
# ("de-latin1"), by default the same word.  The console's is also ly's: the
# login screen is a program on tty1.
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
  # what busybox's loadkmap reads
  keymap = desktop-pkgs.runCommand "console-keymap-${console}" { nativeBuildInputs = [ desktop-pkgs.kbd ]; } ''
    loadkeys --bkeymap --unicode ${desktop-pkgs.lib.escapeShellArg console} > $out || {
      echo "settings.console-keymap: kbd has no usable keymap called ${console}; see ${desktop-pkgs.kbd}/share/keymaps" >&2
      exit 1
    }
  '';
}
