# Using the machine with your fingers: an on-screen keyboard, swipes from the
# edges, the top-left corner as a Super key, and Hexecute, where you draw a
# shape to run a command (teach it with `sixos-hexecute-learn`).
# docs/user-guide.md lists the gestures. Does nothing on a machine without a
# touchscreen.
# Settings:
#   touchscreen-keyboard     { side-margin = 165; height = 240; font = "Iosevka 18"; }
#                            (default: the full width of the screen)
#   touchscreen-corner-size  in pixels (default 44)
{ lib, name, settings, desktop-pkgs, has-mixin, ... }:

let
  p = desktop-pkgs;
  pk = import ./packages.nix { inherit lib p; };   # wvkbd, hexecute, sixos-corner

  inherit (import ../desktop/packages.nix { inherit lib p; }) mangowc;

  kbd-defaults = { side-margin = null; height = null; font = null; };
  kbd = kbd-defaults // (settings.touchscreen-keyboard or { });
  kbd-unknown = lib.subtractLists (lib.attrNames kbd-defaults) (lib.attrNames kbd);

  kbd-args = lib.concatStringsSep " " (
    lib.optional (kbd.side-margin != null) "--side-margin ${toString kbd.side-margin}"
    ++ lib.optional (kbd.height != null) "-L ${toString kbd.height}"
    ++ lib.optional (kbd.font != null) "--fn ${lib.escapeShellArg kbd.font}");

  corner-size = toString (settings.touchscreen-corner-size or 44);

  # What each gesture does. The lock stops a second Hexecute from opening over
  # the first. Its -o matters: without it, a program started from Hexecute
  # would hold the lock until it's closed.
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

  # Started by mango. Finds the touchscreens (a screen, not a pad, not a pen)
  # and starts the keyboard, the corner key and the swipes.
  sixos-touch = p.writeShellApplication {
    name = "sixos-touch";
    # for the corner key's copy and paste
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

  # asks you to draw each shape three times; saved in ~/.config/hexecute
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
