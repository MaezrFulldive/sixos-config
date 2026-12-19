# Helium: Chromium without Google, and the default browser if it's here:
# `(package "helium")`. It plays DRM streams; the first such site asks to
# download Widevine. It only accepts a Widevine it downloaded itself, so
# there's nothing to configure.
#
# This is Helium's own Linux build; nixpkgs has none, and compiling a Chromium takes
# hours. It needs nixpkgs' program loader and its libraries in
# LD_LIBRARY_PATH. libudev-zero replaces systemd's libudev, which finds
# nothing here (and causes a harmless "no version information" message).
# To update: change the version, then get the hash with
#   nix-prefetch-url https://github.com/imputnet/helium-linux/releases/download/<version>/helium-<version>-x86_64_linux.tar.xz
#   nix-hash --to-sri --type sha256 <hash>
{ lib, p }:

let
  version = "0.23.1.1";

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
    # a shell wrapper, because the flags below use shell variables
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
