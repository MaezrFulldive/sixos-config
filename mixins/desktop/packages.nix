# The compositor and the menu, neither of which the pinned nixpkgs has in a
# usable version, used by ./session.nix and ./menu.
#
#   mangowc      0.16.1.  nixpkgs has 0.12.8, which predates mango's touch-
#                screen and drawing-tablet support, the on-screen keyboard
#                protocols and the `touch_*` settings.  0.16 builds against
#                wlroots 0.20 and scenefx 0.5 (nixpkgs: 0.19 and 0.4.1), so
#                both come along.
#   instantmenu  5.2.4, instantOS's menu -- the one every utility in ./menu
#                is made of.  nixpkgs has no package for it at all.  Upstream
#                carries a flake with this same derivation in it, so there is
#                nothing of ours in here beyond the pinned tag: it is only
#                written out again because this repo pins by hash and reads
#                no flakes.
#
# The programs that interpret touches -- the on-screen keyboard, the edge
# swipes, the corner key, Hexecute -- are the touchscreen mixin's
# (mixins/touchscreen), which builds on this one.
{ lib, p }:

let
  wlroots = p.wlroots_0_20;

  scenefx = (p.scenefx.override { wlroots_0_20 = wlroots; }).overrideAttrs (old: rec {
    version = "0.5";
    src = p.fetchFromGitHub {
      owner = "wlrfx";
      repo = "scenefx";
      tag = version;
      hash = "sha256-vUjLG6eubEhJJVa9LPygIcVmNoHwYbSUTJcWEcbxnU4=";
    };
    buildInputs = old.buildInputs ++ [ p.lcms2 ];   # new in 0.5 (colour management)
  });

  mangowc = (p.mangowc.override { inherit scenefx; wlroots_0_20 = wlroots; }).overrideAttrs (old: rec {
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
  # instantOS's menu: items on stdin, the chosen one on stdout, like dmenu,
  # with a Wayland backend of its own (wlr-layer-shell), so it draws on mango
  # without XWayland.  `instantmenu --help`, its man page and `instantmenu
  # skill` describe the item markup and the modes the utilities in ./menu use.
  #
  # It builds two more programs than the menu: `itest` and `instantmenu_path`,
  # which `instantmenu_run` (the shell script in its bin) uses to list the
  # programs on PATH.
  instantmenu = p.rustPlatform.buildRustPackage (finalAttrs: {
    pname = "instantmenu";
    version = "5.2.4";

    src = p.fetchFromGitHub {
      owner = "instantOS";
      repo = "instantMENU";
      tag = "v${finalAttrs.version}";
      hash = "sha256-Xlt9BEZTyahUOWG1gtfPDf4TUnEc5UUPMJPFM+oznq0=";
    };

    cargoHash = "sha256-1lAzX4fjBxRCd+a8tgs3KYvk2ZQ+3xTLwGp+AhxLvIg=";

    # 5.2.4 draws in logical pixels, so on slave1's 1.75x eDP the compositor
    # stretches the menu's buffer up to the panel and the text comes out
    # soft.  The patch moves the menu's own coordinate space to buffer
    # pixels and publishes the result through wp_viewport; its header says
    # why that rather than wl_surface.set_buffer_scale.  Drop it when
    # upstream grows HiDPI support of its own -- it has none as of 5.2.4,
    # the only "hidpi" commits in the repo predate the Rust rewrite.
    #
    # The second one makes Shift+Left/Right move a slider by its big step.
    patches = [
      ../../patches/instantmenu/0001-draw-the-menu-at-the-output-scale.patch
      ../../patches/instantmenu/0002-slide-shift-takes-the-big-step.patch
    ];

    nativeBuildInputs = [ p.pkg-config ];
    buildInputs = with p; [ libxkbcommon libxcb fontconfig ];

    cargoBuildFlags = [ "--bin" "instantmenu" "--bin" "itest" ];
    doCheck = false;    # the tests want a compositor to draw on

    postInstall = ''
      install -Dm644 instantmenu.1 $out/share/man/man1/instantmenu.1
      install -Dm755 instantmenu_path instantmenu_run -t $out/bin
    '';

    meta = {
      description = "Dynamic menu for X11 and Wayland";
      homepage = "https://github.com/instantOS/instantMENU";
      license = lib.licenses.mit;
      mainProgram = "instantmenu";
    };
  });
in
{ inherit scenefx mangowc instantmenu; }
