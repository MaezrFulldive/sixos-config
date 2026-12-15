# Touchscreen programs that nixpkgs doesn't have, or not the way we need.
{ lib, p }:

let
  # Adds --side-margin, so the keys aren't so wide on a laptop screen. wvkbd
  # has to lay the keys out for the narrower width too, or it keeps hiding and
  # showing itself.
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

  # our own: the top-left corner as a Super key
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
