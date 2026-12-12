# Art: Krita (painting), GIMP (images), Blender (3D) and Septabee.
#
# Septabee comes from its own repository,
# https://github.com/MaezrFulldive/septabee-nix, pinned in ../../pins.json
# like every other external source.  That package downloads upstream's own
# prebuilt Linux build (from downloads.septabee.com) and checks it against
# the hash pinned there, so a new machine builds it like anything else --
# there is nothing to put in the Nix store by hand, and `sixos-rebuild
# switch --update` moves to a newer Septabee with the rest of the pins.
#
# The repository builds it with the nixpkgs passed in, which is ours
# (`desktop-pkgs`), so no second nixpkgs is fetched.  Upstream publishes no
# license for Septabee, so it is marked unfree and ../../lib/sources.nix
# allows it by name.
#
# mango 0.16 passes a drawing tablet's pen (pressure, tilt) to programs that
# speak the tablet protocol; not yet tried with Krita.  Map the pen to its
# screen with a `monitor` device rule in mango's config.  The touch panel
# itself is the touchscreen mixin's business (mixins/touchscreen).
#
# Settings (hosts/<name>.nix):
#   septabee-variant   which of upstream's two builds to install:
#                      "linux-offline" (the default): everything included,
#                      about 30 MB, and it needs no network of its own --
#                      which is the point on a laptop used away from home.
#                      "linux": smaller, but it downloads the rest the first
#                      time you run it.
{ name, settings, sources, desktop-pkgs, ... }:

let
  variant = settings.septabee-variant or "linux-offline";

  septabee-nix = import sources.septabee-nix { pkgs = desktop-pkgs; };

  septabee =
    if variant == "linux-offline" then septabee-nix.septabee
    else if variant == "linux" then septabee-nix.septabee-online
    else throw "hosts/${name}.nix: septabee-variant = \"${variant}\": it's \"linux-offline\" or \"linux\"";
in
{
  sw.__input.paths.__append = (with desktop-pkgs; [
    krita
    gimp
    blender
  ]) ++ [ septabee ];
}
