# Discord, the ordinary (Electron) client.  A mixin of its own, in no
# profile, because it isn't free software: a host has to ask for it.
# lib/sources.nix lists it as allowed.  It runs on Wayland (NIXOS_OZONE_WL,
# set by the desktop mixin).
{ desktop-pkgs, ... }:

{
  sw.__input.paths.__append = [ desktop-pkgs.discord ];
}
