# The compositor, in a newer version than the pinned nixpkgs has, used by
# ./session.nix.
#
#   mangowc    0.16.1.  nixpkgs has 0.12.8, which predates mango's touchscreen
#              and drawing-tablet support, the on-screen keyboard protocols
#              and the `touch_*` settings.  0.16 builds against wlroots 0.20
#              and scenefx 0.5 (nixpkgs: 0.19 and 0.4.1), so both come along.
#
# The programs that interpret touches -- the on-screen keyboard, the edge
# swipes, the corner key, Hexecute -- are the touchscreen mixin's
# (mixins/touchscreen), which builds on this one.
{ lib, p }:

let
  wlroots = p.wlroots_0_20;

  scenefx = (p.scenefx.override { wlroots_0_19 = wlroots; }).overrideAttrs (old: rec {
    version = "0.5";
    src = p.fetchFromGitHub {
      owner = "wlrfx";
      repo = "scenefx";
      tag = version;
      hash = "sha256-vUjLG6eubEhJJVa9LPygIcVmNoHwYbSUTJcWEcbxnU4=";
    };
    buildInputs = old.buildInputs ++ [ p.lcms2 ];   # new in 0.5 (colour management)
  });

  mangowc = (p.mangowc.override { inherit scenefx; wlroots_0_19 = wlroots; }).overrideAttrs (old: rec {
    version = "0.16.1";
    src = p.fetchFromGitHub {
      owner = "mangowm";
      repo = "mango";
      tag = version;
      hash = "sha256-0mX95LpyZuMMkEKS1qTiVrpDLeuCzO5hVJdmdpr7SY0=";
    };
    # new in 0.16: the JSON of `mmsg`, and the text drawn by the compositor
    buildInputs = old.buildInputs ++ (with p; [ cjson pango cairo libdrm ]);

    # A touch on a window that takes touch goes to the program, and mango
    # only drives the pointer from touches the program will not take.  That
    # is right nearly always and wrong in two places, so in both of them a
    # touch is made to count as a click instead (which needs
    # touch_enable_mouse_emulation=1, as mixins/touchscreen sets):
    #
    #   in the overview, where a click picks a window (handle_buttonpress)
    #   but a touch went to the program, so tapping a window did nothing;
    #
    #   while Super is held, so that sixos-corner works on every window and
    #   not only on the ones that refuse touch.  Holding the corner holds
    #   Super, mango's mousebind=SUPER,btn_left,moveresize,curmove wants a
    #   button, and without this the second finger went to the program on
    #   anything Qt or GTK and the window never moved.
    #
    # It is patched in unconditionally, with or without the touchscreen
    # mixin: it changes nothing on a machine that never sees a touch, and
    # leaving it alone means every host shares one mango build.
    postPatch = (old.postPatch or "") + ''
      substituteInPlace src/input/touch.h --replace-fail \
        'point->surface && wlr_surface_accepts_touch(point->surface, seat);' \
        'point->surface && wlr_surface_accepts_touch(point->surface, seat) &&
		!(selmon && selmon->isoverview) &&
		!(wlr_seat_get_keyboard(seat) &&
		  (wlr_keyboard_get_modifiers(wlr_seat_get_keyboard(seat)) &
		   WLR_MODIFIER_LOGO));'
    '';
  });
in
{ inherit scenefx mangowc; }
