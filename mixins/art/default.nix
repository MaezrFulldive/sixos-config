# Krita, GIMP, Blender and Septabee. Septabee's realtime audio needs the sound
# mixin; the `setcap` it suggests can't work in its sandbox.
# Setting: septabee-variant, "linux-offline" (default) or "linux" (smaller,
# downloads the rest when first run)
{ lib, name, settings, sources, desktop-pkgs, has-mixin, ... }:

let
  variant = settings.septabee-variant or "linux-offline";

  septabee-nix = import sources.septabee-nix { pkgs = desktop-pkgs; };

  septabee =
    if variant == "linux-offline" then septabee-nix.septabee
    else if variant == "linux" then septabee-nix.septabee-online
    else throw "hosts/${name}.nix: septabee-variant = \"${variant}\": it's \"linux-offline\" or \"linux\"";

  # what Septabee says it needs
  wanted-rtprio = septabee.passthru.realtime.rtprio or 99;

  # only a warning: Septabee works without it, just not in realtime
  warn-no-sound = lib.warnIf (!has-mixin "sound")
    "hosts/${name}.nix has the art mixin without the sound mixin: Septabee will run, but its realtime thread priority check will fail, since mixins/sound.nix is what raises rtprio to ${toString wanted-rtprio} for the login session";
in
warn-no-sound
{
  sw.__input.paths.__append = (with desktop-pkgs; [
    krita
    gimp
    blender
  ]) ++ [ septabee ];
}
