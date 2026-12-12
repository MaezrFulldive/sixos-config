# The touchscreen, on top of the `desktop` mixin: what turns a laptop with a
# touch panel into one you can use with a finger alone.  Leave this mixin out
# and the desktop is keyboard, touchpad and mouse only -- mango still accepts
# touches, nothing starts to interpret them.
#
# What it adds, all of it started by mango's `exec-once=sixos-touch`:
#
#   an on-screen keyboard (wvkbd), hidden until a gesture asks for it
#
#   edge swipes (lisgd), on every touchscreen the machine has:
#     in from the right   next workspace      in from the left   previous one
#     in from the bottom  mango's overview
#
#   the top-left corner as a modifier key (sixos-corner, ./sixos-corner.c):
#     tap it              Hexecute            hold it            Super, so a
#     hold + two fingers  copy                                   second finger
#     hold + three        paste                                  drags a window
#
#   Hexecute: draw a shape anywhere, it runs a command.  Teach it the shapes
#   with `sixos-hexecute-learn` (once, per shape); they run `sixos-gesture
#   keyboard | overview | workspace-left | workspace-right | resize |
#   volume-up | volume-down | mute`, which is also what the swipes call.
#
# and, in /etc/mango/touchscreen.conf (which the desktop mixin's
# /etc/mango/sixos.conf `source=`s when a host has this mixin),
# `touch_enable_mouse_emulation`, which everything above needs and mango has
# off by default: with it, a tap counts as a click in programs that have no
# touch support of their own.
#
# The four-finger touchpad gestures are not here: they are mango's own
# `gesturebind` lines, in the desktop mixin, and want no touchscreen.
#
# Settings (hosts/<name>.nix):
#   touchscreen-keyboard     the on-screen keyboard's size and font, which
#                            depend on the screen it is drawn on.  Anything
#                            left out stays wvkbd's own default: a keyboard
#                            the full width of the screen.
#                              { side-margin = 165;        # px left empty
#                                height = 240;             # px, landscape
#                                font = "Iosevka 18"; }
#                            hosts/slave1.nix has the arithmetic for a
#                            1920x1080 panel at mango's 1.75 scale.
#   touchscreen-corner-size  how many pixels square the top-left corner key
#                            is (default 44, about a fingertip)
{ lib, name, settings, desktop-pkgs, has-mixin, ... }:

let
  p = desktop-pkgs;
  pk = import ./packages.nix { inherit lib p; };   # wvkbd, hexecute, sixos-corner

  # `mmsg`, to tell mango what a gesture means.  The compositor itself is the
  # desktop mixin's (mixins/desktop/packages.nix); this is the same
  # derivation, so nothing is built twice.
  inherit (import ../desktop/packages.nix { inherit lib p; }) mangowc;

  kbd-defaults = { side-margin = null; height = null; font = null; };
  kbd = kbd-defaults // (settings.touchscreen-keyboard or { });
  kbd-unknown = lib.subtractLists (lib.attrNames kbd-defaults) (lib.attrNames kbd);

  # only the settings the host actually gave; the rest are wvkbd's defaults
  kbd-args = lib.concatStringsSep " " (
    lib.optional (kbd.side-margin != null) "--side-margin ${toString kbd.side-margin}"
    ++ lib.optional (kbd.height != null) "-L ${toString kbd.height}"
    ++ lib.optional (kbd.font != null) "--fn ${lib.escapeShellArg kbd.font}");

  corner-size = toString (settings.touchscreen-corner-size or 44);

  # What a gesture does.  Hexecute runs its commands with `sh -c`, and lisgd
  # cuts its command at the first comma, so both call this: it is also the
  # name to teach Hexecute (`hexecute --learn "sixos-gesture keyboard"`, or
  # sixos-hexecute-learn).
  #
  # The flock keeps a second Hexecute from opening over the first.  It needs
  # -o (close the lock's fd before exec): Hexecute starts what a shape asks
  # for and exits, but that program inherits the fd, and a flock lives on the
  # open file, not the process.  Without -o, drawing the shape for a terminal
  # left the lock held for as long as the terminal stayed open, and every
  # later swipe from the top did nothing at all.
  sixos-gesture = p.writeShellApplication {
    name = "sixos-gesture";
    runtimeInputs = with p; [ procps util-linux wireplumber ] ++ [ pk.hexecute mangowc ];
    text = ''
      case "''${1:-}" in
        workspace-left)  mmsg dispatch viewtoleft,0 ;;
        workspace-right) mmsg dispatch viewtoright,0 ;;
        overview)        mmsg dispatch toggleoverview ;;
        resize)          mmsg dispatch moveresize,curresize ;;
        hexecute)        flock -n -o "$XDG_RUNTIME_DIR/hexecute.lock" hexecute ;;
        keyboard)        pkill -RTMIN -x wvkbd-mobintl ;;
        volume-up)       wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+ ;;
        volume-down)     wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%- ;;
        mute)            wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle ;;
        *) echo "usage: sixos-gesture workspace-left|workspace-right|overview|resize|hexecute|keyboard|volume-up|volume-down|mute" >&2; exit 2 ;;
      esac
    '';
  };

  # Started by mango (exec-once, so it has mango's environment): the
  # on-screen keyboard (hidden; `sixos-gesture keyboard` shows and hides it),
  # sixos-corner for the top-left corner, and, for each touchscreen, lisgd
  # with the edge swipes:
  #   in from the right   next workspace      in from the left   previous
  #   in from the bottom  overview
  # A touchscreen is an input device that is "direct" (a screen, not a pad),
  # reports multitouch positions, and isn't a pen.  Nothing is started if the
  # machine has none, so this mixin costs a host without a touch panel only
  # the programs in its `sw`.
  sixos-touch = p.writeShellApplication {
    name = "sixos-touch";
    # wl-clipboard and wtype are what sixos-corner's copy and paste run
    runtimeInputs = with p; [ lisgd procps coreutils wl-clipboard wtype ]
      ++ [ pk.wvkbd pk.sixos-corner sixos-gesture ];
    text = ''
      # a previous session's, if mango was killed
      pkill -x lisgd || true
      pkill -x wvkbd-mobintl || true
      pkill -x sixos-corner || true

      # The on-screen keyboard, hidden until `sixos-gesture keyboard`.  Its
      # size comes from the host's touchscreen-keyboard setting; with none,
      # wvkbd lays itself out across the whole screen.
      wvkbd-mobintl --hidden ${kbd-args} &

      # The touchpad: a pointer that is not a screen and reports multitouch
      # positions.  sixos-corner watches its top-left corner, nothing else.
      pad=
      for ev in /sys/class/input/event*; do
        d=$ev/device
        [ -r "$d/properties" ] && [ -r "$d/capabilities/abs" ] || continue
        props=$(cat "$d/properties")
        abs=$(cat "$d/capabilities/abs")
        # INPUT_PROP_POINTER is bit 0, INPUT_PROP_DIRECT is bit 1
        (( (0x$props & 1) != 0 )) || continue
        (( (0x$props & 2) == 0 )) || continue
        (( ((0x''${abs##* } >> 53) & 1) == 1 )) || continue
        pad=/dev/input/$(basename "$ev")
        break
      done

      for ev in /sys/class/input/event*; do
        d=$ev/device
        [ -r "$d/properties" ] && [ -r "$d/capabilities/abs" ] && [ -r "$d/capabilities/key" ] || continue
        props=$(cat "$d/properties")
        abs=$(cat "$d/capabilities/abs")
        read -ra key <<< "$(cat "$d/capabilities/key")"
        # INPUT_PROP_DIRECT is bit 1; ABS_MT_POSITION_X is bit 53 (the last word)
        (( (0x$props & 2) != 0 )) || continue
        (( ((0x''${abs##* } >> 53) & 1) == 1 )) || continue
        # BTN_TOOL_PEN is bit 320: bit 0 of the sixth word from the right
        n=''${#key[@]}
        if (( n > 5 )) && (( (0x''${key[n-6]} & 1) == 1 )); then continue; fi

        # one corner is enough, however many touchscreens there are
        if [ -z "''${corner:-}" ]; then
          corner=yes
          if [ -n "$pad" ]; then
            sixos-corner -d "/dev/input/$(basename "$ev")" -s ${corner-size} -p "$pad" &
          else
            sixos-corner -d "/dev/input/$(basename "$ev")" -s ${corner-size} &
          fi
        fi

        lisgd -d "/dev/input/$(basename "$ev")" \
          -g "1,RL,R,*,R,sixos-gesture workspace-right" \
          -g "1,LR,L,*,R,sixos-gesture workspace-left" \
          -g "1,DU,B,*,R,sixos-gesture overview" &
      done
      wait
    '';
  };

  # Teach Hexecute the shapes for sixos-gesture's commands: it opens once per
  # command; draw its shape three times.  They are saved in
  # ~/.config/hexecute/gestures.json (a file of yours: copy it into
  # dotfiles/ of sixos-config to keep it with the rest).
  sixos-hexecute-learn = p.writeShellApplication {
    name = "sixos-hexecute-learn";
    runtimeInputs = [ pk.hexecute sixos-gesture ];
    text = ''
      if [ $# -eq 0 ]; then
        set -- keyboard overview workspace-left workspace-right volume-up volume-down mute
      fi
      for g in "$@"; do
        echo "Draw the shape for '$g' three times."
        hexecute --learn "sixos-gesture $g"
      done
      hexecute --list
    '';
  };

  # /etc/mango/touchscreen.conf.  mixins/desktop puts a `source=` line for
  # this file at the end of /etc/mango/sixos.conf when the host has this
  # mixin, and your own ~/.config/mango/config.conf reaches it through the
  # same chain, so there is nothing to add by hand.
  touchscreen-conf = p.writeText "mango-touchscreen.conf" ''
    # Added by sixos-config (mixins/touchscreen), through the `source=` line
    # in /etc/mango/sixos.conf.

    # touch_enable is mango's own default; it is written out so that turning
    # the touchscreen off is a matter of leaving the mixin out, not of
    # trusting a default to stay what it is.
    touch_enable=1

    # This one mango has off.  A touch on a window that takes touch goes to
    # the program, and mango drives the pointer only from touches the program
    # will not take -- so with this on, a tap becomes a click in everything
    # that has no touch support of its own.  sixos-corner needs it too:
    # holding the corner holds Super, and mango's move/resize mousebinds want
    # a button.
    touch_enable_mouse_emulation=1

    # the on-screen keyboard, the top-left corner, the edge swipes
    exec-once=sixos-touch
  '';
in
assert has-mixin "desktop" || throw "hosts/${name}.nix: the touchscreen mixin needs the desktop mixin (it is mango's touch setup)";
assert kbd-unknown == [ ] || throw "hosts/${name}.nix: touchscreen-keyboard: unknown attribute(s) ${toString kbd-unknown}; it has ${toString (lib.attrNames kbd-defaults)}";

{
  sw.__input.paths.__append = [
    sixos-touch             # started by mango (touchscreen-conf below)
    sixos-gesture           # what a swipe or a shape does
    sixos-hexecute-learn    # teach Hexecute the shapes
    pk.wvkbd                # the on-screen keyboard
    pk.sixos-corner         # the top-left corner
    pk.hexecute             # draw a shape to run a command
    p.lisgd                 # the edge swipes
  ];

  extra-configuration-links."etc/mango/touchscreen.conf".__assign = touchscreen-conf;
}
