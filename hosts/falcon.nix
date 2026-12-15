# falcon: the ThinkPad Yoga 260, the other laptop for drawing on the go.  No
# programming tools; the art programs instead.
{ mixins, profiles, ... }:

{
  settings = {
    username = "maezr";
    timezone = "America/Phoenix";

    # kernel modules the initrd needs to find the root disk; the installer
    # detects them, change this if it says otherwise (SATA: [ "ahci" "sd_mod" ])
    root-disk-modules = [ "nvme" ];

    # No `fingerprint-driver` here: the Yoga 260's reader is one stock
    # libfprint supports, which is the default.  (slave1's X280 reader is
    # not, and sets it to "validity".)

    # The on-screen keyboard is wvkbd's own size, the full width of the
    # screen.  To make the keys squarer, as on slave1, measure the panel's
    # logical width and leave some of it empty:
    # touchscreen-keyboard = { side-margin = 165; height = 240; font = "Iosevka 18"; };

    # Septabee is the "linux-offline" build, which needs no network of its
    # own.  The smaller one, which downloads the rest on first run:
    # septabee-variant = "linux";
    # A newer Septabee build than mixins/art/septabee.nix's:
    # septabee-archive = { name = "septabee_linux_B_T34.7z"; sha256 = "..."; };
  };

  # The desktop, the touchscreen and the fingerprint reader are all in
  # profiles.laptop (docs/mixins.md).
  mixins = profiles.laptop ++ (with mixins; [
    art            # Krita, GIMP, Blender, Septabee
    discord
  ]) ++ profiles.personal;   # my files and my defaults, last: taste, not function
}
