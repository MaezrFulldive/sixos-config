# Helium 0.23.1.1, from upstream's own prebuilt Linux build.
#
# nixpkgs has no Helium at all (26.05 has only the Python module of that
# name), and there is nothing to build from source either: Helium is a
# Chromium fork, so a source build is a Chromium build -- hours of compiling
# on a machine like this one.  Upstream publishes a plain tarball per
# release, which is what this takes, exactly the way the Septabee package
# (mixins/art) takes upstream's: pinned by hash, so a new machine builds it
# like anything else.
#
# A prebuilt Chromium expects an FHS system, so there are two things to fix:
#
#   the interpreter  the binaries ask for /lib64/ld-linux-x86-64.so.2, which
#                    no NixOS-like system has; patchelf points them at the
#                    glibc this stdenv uses.
#   the libraries    Chromium opens most of its libraries with dlopen (GTK,
#                    PulseAudio, VA-API, Vulkan, libudev ...), and dlopen
#                    does not look at a RUNPATH, so the wrapper has to put
#                    them all in LD_LIBRARY_PATH.  Hence the long dep list;
#                    it is nixpkgs' list for the other prebuilt Chromiums
#                    (pkgs/applications/networking/browsers/brave).
#
# One entry in it is ours, not nixpkgs': libudev-zero instead of systemd's
# libudev.  sixos runs mdevd, not udevd, and systemd's libudev only reports
# what udevd has processed -- so with the usual one Helium would find no
# devices at all (mixins/desktop/session.nix says the same about mango).
# Having it in LD_LIBRARY_PATH first also keeps mango's own libudev-zero
# from being shadowed, since Helium is started from mango.  It costs one
# harmless line on stderr at every start ("libudev.so.1: no version
# information available"): libudev-zero exports the same symbols without
# systemd's version tags, which is the whole point of it.
#
# To move to a newer Helium: put the version below, then take the hash from
#   nix-prefetch-url https://github.com/imputnet/helium-linux/releases/download/<version>/helium-<version>-x86_64_linux.tar.xz
# (`nix-hash --to-sri --type sha256 <hash>` writes it the way `hash` wants).
{ lib, p }:

let
  version = "0.23.1.1";

  # Everything Helium links against or dlopens.  libudev-zero: see above.
  deps = with p; [
    alsa-lib at-spi2-atk at-spi2-core atk cairo cups dbus expat fontconfig
    freetype gdk-pixbuf glib gtk3 libdrm libGL libgbm libkrb5 libudev-zero
    libuuid libX11 libxcb libXcomposite libXcursor libXdamage libXext
    libXfixes libXi libxkbcommon libXrandr libXrender libxshmfence
    libXScrnSaver libXtst nspr nss pango pciutils pipewire snappy wayland
    zlib
    stdenv.cc.cc.lib         # libstdc++, for the bundled Qt shims
    libpulseaudio            # sound: Helium speaks PulseAudio, pipewire-pulse answers
    libva                    # hardware video decoding (--enable-features=... below)
    vulkan-loader            # ANGLE and Dawn dlopen libvulkan.so.1 by name
  ];

  rpath = lib.makeLibraryPath deps;
in
p.stdenv.mkDerivation {
  pname = "helium";
  inherit version;

  src = p.fetchurl {
    url = "https://github.com/imputnet/helium-linux/releases/download/${version}/helium-${version}-x86_64_linux.tar.xz";
    hash = "sha256-LCA5bPq+nVVFA/bHVLfWRuAV2fJgeAsJVl79h2xsV50=";
  };

  dontConfigure = true;
  dontBuild = true;
  dontPatchELF = true;        # the installPhase does it, with the rpath above
  dontStrip = true;           # it is already stripped, and crashpad wants its build id

  nativeBuildInputs = [
    # makeShellWrapper, not makeBinaryWrapper: the wrapper below has shell
    # parameter expansions in its flags (the NIXOS_OZONE_WL ones).
    (p.wrapGAppsHook3.override { makeWrapper = p.makeShellWrapper; })
  ];

  buildInputs = with p; [
    glib gsettings-desktop-schemas gtk3   # GSETTINGS_SCHEMAS_PATH, for GTK dialogs
    adwaita-icon-theme                    # XDG_ICON_DIRS, for their icons
  ];

  installPhase = ''
    runHook preInstall

    mkdir -p $out/bin $out/opt/helium
    cp -r . $out/opt/helium

    # Upstream's wrapper sets CHROME_WRAPPER and the LD_LIBRARY_PATH for the
    # libraries shipped beside the binary (libEGL, swiftshader ...).  It asks
    # packagers to say who they are, for bug reports.
    substituteInPlace $out/opt/helium/helium-wrapper \
      --replace-fail '#!/bin/sh' '#!${p.runtimeShell}' \
      --replace-fail 'CHROME_VERSION_EXTRA="custom"' 'CHROME_VERSION_EXTRA="sixos"'
    ln -s $out/opt/helium/helium-wrapper $out/bin/helium

    for exe in helium helium_crashpad_handler chromedriver; do
      patchelf \
        --set-interpreter "$(cat $NIX_CC/nix-support/dynamic-linker)" \
        --set-rpath "${rpath}" \
        $out/opt/helium/$exe
    done

    # ANGLE loads this one by absolute path, and only the NixOS-patched
    # loader finds the ICDs under /run/opengl-driver (same fix as brave's).
    rm $out/opt/helium/libvulkan.so.1
    ln -s ${lib.getLib p.vulkan-loader}/lib/libvulkan.so.1 $out/opt/helium/libvulkan.so.1

    install -Dm644 $out/opt/helium/helium.desktop $out/share/applications/helium.desktop
    install -Dm644 $out/opt/helium/product_logo_256.png \
      $out/share/icons/hicolor/256x256/apps/helium.png

    runHook postInstall
  '';

  preFixup = ''
    gappsWrapperArgs+=(
      --prefix LD_LIBRARY_PATH : ${rpath}
      --suffix PATH : ${lib.makeBinPath (with p; [ xdg-utils coreutils ])}
      --add-flags "--enable-features=AcceleratedVideoDecodeLinuxGL,AcceleratedVideoEncoder"
      --add-flags "\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-wayland-ime=true}}"
    )
  '';

  # Catches a missing library straight away, rather than at the first click
  # on the menu entry.
  doInstallCheck = true;
  installCheckPhase = ''
    $out/opt/helium/helium --version
  '';

  meta = {
    description = "Private, fast and honest web browser (Chromium fork)";
    homepage = "https://helium.computer";
    license = lib.licenses.gpl3Only;
    mainProgram = "helium";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
