# Everyday programs: KeePassXC (passwords) and Discord.
#
# On a host that also has the `desktop` mixin, KeePassXC is more than a
# program in the menu: it is the machine's keyring, the thing that answers
# when any program wants to store a password (there is no gnome-keyring).
# What wires it up is `secrets` in mixins/desktop/session.nix, which asks
# `has-mixin "apps"` -- so taking this mixin out of a host leaves that host
# with no keyring.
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
