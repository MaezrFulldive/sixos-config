# The touchscreen programs the pinned nixpkgs doesn't have, or doesn't have
# in a good enough version, used by ./default.nix.
#
#   hexecute   draw a shape on the screen to run a command
#              (https://github.com/m31-galaxy/Hexecute), a Go program, from a
#              pinned commit
#   wvkbd      the on-screen keyboard, nixpkgs' own plus one option it has
#              no equivalent of: --side-margin, which narrows it
#
# and one program of our own, which nothing else does:
#
#   sixos-corner  the top-left corner of the touchscreen as a modifier key
#                 (./sixos-corner.c)
#
# lisgd, the edge swipes, is in nixpkgs as it is.  mango's own touch support
# (0.16, and the patch that lets a touch count as a click in the overview and
# while Super is held) is part of the compositor, in
# mixins/desktop/packages.nix.
{ lib, p }:

let
  # wvkbd always fills the edge it is anchored to, so on a 1920-wide laptop
  # the keys come out wide and flat.  --side-margin <px> leaves that much
  # empty at the left and the right: a surface anchored to both edges is
  # shrunk by its margins, so the keyboard narrows, the keys get squarer and
  # it needs less height for the same key size.  Upstream has no such option
  # (it offers only -H and -L, the height).
  #
  # Three of the four edits only add the option; the fourth is the one that
  # makes it work.  wvkbd learns the screen's width from a throwaway layer
  # surface anchored to all four edges, lays the keys out for that width,
  # and tears the keyboard down and builds it again whenever the size the
  # compositor hands it is not the size it expected.  A margin alone there-
  # fore span it in a hide/show loop with nothing ever drawn: the margin has
  # to come off the width it lays out for as well.
  wvkbd = p.wvkbd.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace main.c \
        --replace-fail \
          'ZWLR_LAYER_SURFACE_V1_ANCHOR_RIGHT;' \
          'ZWLR_LAYER_SURFACE_V1_ANCHOR_RIGHT;
static int32_t side_margin = 0;' \
        --replace-fail \
          'zwlr_layer_surface_v1_set_anchor(layer_surface, anchor);' \
          'zwlr_layer_surface_v1_set_anchor(layer_surface, anchor);
    zwlr_layer_surface_v1_set_margin(layer_surface, 0, side_margin, 0,
                                     side_margin);' \
        --replace-fail \
          '} else if (!strcmp(argv[i], "-l")) {' \
          '} else if (!strcmp(argv[i], "--side-margin")) {
            if (i >= argc - 1) {
                usage(argv[0]);
                exit(1);
            }
            side_margin = atoi(argv[++i]);
        } else if (!strcmp(argv[i], "-l")) {' \
        --replace-fail \
          '    available_width = w;' \
          '    available_width = (w > (uint32_t)(2 * side_margin))
                        ? w - 2 * side_margin
                        : w;'
    '';
  });

  # The top-left corner of the touchscreen, as a modifier key: tap it for
  # Hexecute, hold it to drag windows with a second finger, hold it and tap
  # two or three fingers to copy or paste.  ./sixos-corner.c says how.
  # Its two protocols come from wvkbd, which carries the same pair.
  sixos-corner = p.stdenv.mkDerivation {
    pname = "sixos-corner";
    version = "1";
    src = ./sixos-corner.c;
    dontUnpack = true;
    nativeBuildInputs = with p; [ pkg-config wayland-scanner ];
    buildInputs = with p; [ wayland libxkbcommon ];
    buildPhase = ''
      runHook preBuild
      for x in xdg-shell wlr-layer-shell-unstable-v1 \
               virtual-keyboard-unstable-v1; do
        wayland-scanner client-header < ${p.wvkbd.src}/proto/$x.xml \
          > $x-client-protocol.h
        wayland-scanner private-code  < ${p.wvkbd.src}/proto/$x.xml \
          > $x-protocol.c
      done
      $CC -O2 -Wall -Wno-unused-parameter -o sixos-corner $src *-protocol.c \
        -I. $(pkg-config --cflags --libs wayland-client xkbcommon)
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      install -Dm755 sixos-corner $out/bin/sixos-corner
      runHook postInstall
    '';
    meta.mainProgram = "sixos-corner";
  };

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
{ inherit hexecute wvkbd sixos-corner; }
