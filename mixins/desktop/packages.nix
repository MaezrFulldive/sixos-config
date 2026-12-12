# Programs for touchscreens and pens that the pinned nixpkgs doesn't have in a
# good enough version, used by ./session.nix.
#
#   mangowc    0.16.1.  nixpkgs has 0.12.8, which predates mango's touchscreen
#              and drawing-tablet support, the on-screen keyboard protocols
#              and the `touch_*` settings.  0.16 builds against wlroots 0.20
#              and scenefx 0.5 (nixpkgs: 0.19 and 0.4.1), so both come along.
#   hexecute   draw a shape on the screen to run a command
#              (https://github.com/m31-galaxy/Hexecute), a Go program, from a
#              pinned commit
#
# (wvkbd, the on-screen keyboard, and lisgd, edge swipes on the touchscreen,
# are in nixpkgs as they are.)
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

    # In the overview, a click on a window picks it (handle_buttonpress), but
    # a touch on a window that accepts touch goes to the program instead, so
    # tapping a window there did nothing.  While the overview is open, treat
    # touches as clicks (needs touch_enable_mouse_emulation=1, which
    # ./session.nix sets).
    postPatch = (old.postPatch or "") + ''
      substituteInPlace src/input/touch.h --replace-fail \
        'point->surface && wlr_surface_accepts_touch(point->surface, seat);' \
        'point->surface && wlr_surface_accepts_touch(point->surface, seat) &&
		!(selmon && selmon->isoverview);'
    '';
  });

  hexecute = p.buildGoModule rec {
    pname = "hexecute";
    version = "unstable-2026-06-25";
    src = p.fetchFromGitHub {
      owner = "m31-galaxy";
      repo = "Hexecute";
      rev = "80dbfa930a3fd0a3b08a6cad154b0173c94db64d";
      hash = "sha256-8003XFGgXUGE47ttuAVXT0MtIXrbggTppzTcnMHZDxA=";
    };
    vendorHash = "sha256-CIlYhcX7F08Xwrr3/0tkgrfuP68UU0CeQ+HV63b6Ddg=";

    nativeBuildInputs = with p; [ pkg-config makeWrapper ];
    buildInputs = with p; [ wayland wayland-protocols libxkbcommon libGL libGLU mesa libx11 ];

    # its EGL finds Mesa's driver here (sixos has no /run/opengl-driver)
    postFixup = ''
      wrapProgram $out/bin/hexecute \
        --prefix __EGL_VENDOR_LIBRARY_DIRS : "${p.mesa}/share/glvnd/egl_vendor.d" \
        --prefix LIBGL_DRIVERS_PATH : "${p.mesa}/lib/dri"
    '';

    meta = {
      description = "Launch apps by drawing shapes on the screen";
      homepage = "https://github.com/m31-galaxy/Hexecute";
      license = lib.licenses.gpl3Only;
      mainProgram = "hexecute";
    };
  };
in
{ inherit scenefx mangowc hexecute; }
