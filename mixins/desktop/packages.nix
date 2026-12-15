# mango and instantmenu. nixpkgs' mango is too old (no touch support), and it
# has no instantmenu.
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
    buildInputs = old.buildInputs ++ (with p; [ cjson pango cairo libdrm ]);

    # Make a touch count as a click in two places: in the overview, so you can
    # tap a window, and while Super is held, so the touchscreen's corner key
    # can drag any window. Every host gets this, so there's one mango to
    # build.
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

    # 0001: sharp text on high-resolution screens. 0002: Shift+arrow moves a
    # slider faster.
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
