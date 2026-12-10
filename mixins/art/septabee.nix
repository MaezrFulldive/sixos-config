# Septabee, from a Linux build you have (a .7z with the `septabee` program,
# its theme and fonts).  It isn't downloadable, and this repository is
# public, so the archive isn't in here: add it to the Nix store once, on
# the machine, from wherever it is:
#
#   nix-store --add-fixed sha256 septabee_linux_B_T33.7z
#
# and `sixos-rebuild switch` again.  Until then `septabee` only says this.
#
# Septabee unpacks helper programs into ~/.cache/septabee and runs them.
# They expect a usual Linux system (/lib64/ld-linux-x86-64.so.2, libraries
# in /usr/lib), so it runs in one: buildFHSEnv, a private namespace that
# looks like one, made of the libraries it uses (GTK 3, Vulkan, Wayland,
# PipeWire and JACK ...).
{ lib
, desktop-pkgs
, archive ? null   # { name; sha256; }, a newer build than the default below
}:

let
  p = desktop-pkgs;
  a = if archive != null then archive else {
    name = "septabee_linux_B_T33.7z";
    sha256 = "0ddcyhg5r9iaivdrsmszpdjgfwqn0fm28291fqjpn0hi7j5rg0fb";
  };

  src = p.requireFile {
    inherit (a) name sha256;
    message = ''
      Septabee isn't downloadable; add your copy to the Nix store with
        nix-store --add-fixed sha256 ${a.name}
    '';
  };
  # Is it in the store already?  (Without it, the rest of the system still
  # builds, with the `septabee` below that says what to do.)
  have-src = builtins.pathExists (builtins.unsafeDiscardStringContext src.outPath);

  unpacked = p.runCommand "septabee-unpacked" { nativeBuildInputs = [ p._7zz ]; } ''
    7zz x ${src} -o"$TMPDIR/x" > /dev/null
    mkdir -p $out/lib
    cp -r "$TMPDIR/x/linux" $out/lib/septabee
    chmod +x $out/lib/septabee/septabee
  '';

  fhs = p.buildFHSEnv {
    name = "septabee";
    targetPkgs = pkgs: with pkgs; [
      # what it loaded on a desktop (traced), by area
      glib gtk3 gdk-pixbuf librsvg cairo pango atk at-spi2-atk
      libdecor
      wayland libxkbcommon xkeyboard_config
      vulkan-loader mesa libGL libdrm
      libx11 libxcursor libxrandr libxi libxinerama libxext libxfixes
      libxcomposite libxdamage libxrender libxcb libxshmfence libxcb-keysyms
      pipewire pipewire.jack alsa-lib
      dbus fontconfig freetype zlib zstd expat sqlite icu libudev-zero
      adwaita-icon-theme hicolor-icon-theme
    ];
    runScript = "${unpacked}/lib/septabee/septabee";
    meta.description = "Septabee (from ${a.name})";
  };

  missing = p.writeShellScriptBin "septabee" ''
    echo "septabee isn't installed yet: add ${a.name} to the Nix store," >&2
    echo "  nix-store --add-fixed sha256 /path/to/${a.name}" >&2
    echo "then run  sixos-rebuild switch  again." >&2
    exit 1
  '';
in
if have-src then fhs
else lib.warn "Septabee: ${a.name} isn't in the Nix store, so `septabee` only says how to add it (mixins/art/septabee.nix)" missing
