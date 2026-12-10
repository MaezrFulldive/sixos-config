# Everyday programs: KeePassXC (passwords) and Discord.
#
# Discord isn't free software; lib/sources.nix lists it as allowed.  It runs
# on Wayland (NIXOS_OZONE_WL, set by the desktop mixin).
{ desktop-pkgs, ... }:

{
  sw.__input.paths.__append = with desktop-pkgs; [
    keepassxc
    discord
  ];
}
