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
# Septabee's setup screen checks for realtime thread priority, and getting
# that is the *sound* mixin's job, not this one's: mixins/sound.nix raises
# `rtprio` (and `memlock`) for the `_audio` group on the login session, and
# that is what reaches Septabee through its bubblewrap sandbox.  Two notes,
# because every obvious shortcut here is a dead end:
#
#   * The ceiling has to be 99, the kernel's maximum, not the 95 that
#     limits.conf examples show.  Septabee's check runs `septabee-sounds
#     --realtime-poke`, which asks for `RLIMIT_RTPRIO` 99 outright --
#     higher than the 83 it then runs its audio threads at -- and from 95
#     that is a hard-limit raise, which needs CAP_SYS_RESOURCE and fails.
#
#   * `setcap cap_sys_nice,cap_sys_resource=ep` on Septabee's binary is
#     what Septabee itself suggests, and it cannot work: bubblewrap sets
#     PR_SET_NO_NEW_PRIVS, so the kernel ignores file capabilities on exec,
#     and the poke is a helper rewritten under ~/.cache on every launch
#     rather than the store path one would mark.
#
# mixins/sound.nix and septabee-nix's package.nix both carry the long
# version; `septabee.passthru.realtime` carries the numbers.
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
{ lib, name, settings, sources, desktop-pkgs, has-mixin, ... }:

let
  variant = settings.septabee-variant or "linux-offline";

  septabee-nix = import sources.septabee-nix { pkgs = desktop-pkgs; };

  septabee =
    if variant == "linux-offline" then septabee-nix.septabee
    else if variant == "linux" then septabee-nix.septabee-online
    else throw "hosts/${name}.nix: septabee-variant = \"${variant}\": it's \"linux-offline\" or \"linux\"";

  # What Septabee wants, read from the package that wants it rather than
  # written out again here.  `or 99` so this still evaluates against a pin
  # from before septabee-nix carried the number.
  wanted-rtprio = septabee.passthru.realtime.rtprio or 99;

  # Not an assertion: Krita, GIMP and Blender don't care, and Septabee
  # itself runs fine without realtime audio -- it only says so on its setup
  # screen.  A warning, because a host with art and no sound loses that
  # silently, and the next person to look would reasonably go hunting in
  # this mixin rather than in sound.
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
