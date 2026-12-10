# falcon: the laptop for drawing on the go.  No programming tools; the
# art programs instead.
{ mixins, profiles, ... }:

{
  settings = {
    username = "maezr";

    # kernel modules the initrd needs to find the root disk; the installer
    # detects them, change this if it says otherwise (SATA: [ "ahci" "sd_mod" ])
    root-disk-modules = [ "nvme" ];

    # A newer Septabee build than mixins/art/septabee.nix's:
    # septabee-archive = { name = "septabee_linux_B_T34.7z"; sha256 = "..."; };
  };

  mixins = profiles.laptop ++ (with mixins; [
    art            # Krita, GIMP, Blender, Septabee
  ]);
}
