# Art: Krita (painting), GIMP (images), Blender (3D) and Septabee
# (./septabee.nix).
#
# Settings (hosts/<name>.nix):
#   septabee-archive   which Septabee build to install, when there is a
#                      newer one than ./septabee.nix's:
#                      { name = "septabee_linux_B_T34.7z"; sha256 = "..."; }
#                      (sha256: `nix-hash --type sha256 --flat --base32 FILE`)
#
# mango 0.16 passes a drawing tablet's pen (pressure, tilt) to programs that
# speak the tablet protocol; not yet tried with Krita.  Map the pen to its
# screen with a `monitor` device rule in mango's config.
{ lib, settings, desktop-pkgs, ... }:

{
  sw.__input.paths.__append = with desktop-pkgs; [
    krita
    gimp
    blender
    (import ./septabee.nix {
      inherit lib desktop-pkgs;
      archive = settings.septabee-archive or null;
    })
  ];
}
