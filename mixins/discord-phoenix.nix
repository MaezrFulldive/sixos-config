# Discord Phoenix: Discord's own rewrite of the desktop client in Rust (on
# GPUI), with no Electron, no Chromium and no web app inside it.  It is
# still a development build: Discord ships it behind a gate that refuses any
# account it hasn't let in.
#
# The package comes from nix-discord-phoenix-patched,
# https://github.com/Nishimara/nix-discord-phoenix-patched, pinned in
# ../pins.json like every other external source.  It fetches Discord's own
# build (development.dl2.discordapp.net, hash pinned upstream) and runs
# Vendicated's DiscordPhoenixPatcher over it, which rewrites that gate out
# of the host binary; the patcher is pinned here too, because upstream's
# flake takes it as an input of its own.  Nothing has to be put in the Nix
# store by hand, and `sixos-rebuild switch --update` moves to a newer
# Phoenix with the rest of the pins.  The Nix code is MIT; Phoenix itself is
# not free software, so ../lib/sources.nix allows `discord-phoenix` by name.
#
# This is a second program, not a replacement: the `discord` mixin's Electron
# Discord is `discord` and stays where it is, so a host can have both and
# fall back when a Phoenix build breaks (and they do break -- it is an
# unfinished client that changes without notice).
#
# GStreamer is the media side of it: Phoenix's host and its media helpers
# dlopen GStreamer and look for its plugins in GST_PLUGIN_SYSTEM_PATH_1_0 --
# that is what decodes and encodes video for a call, a camera or a shared
# screen.  The package brings the plugins it needs with it (inside the FHS
# sandbox they are /usr/lib/gstreamer-1.0, and buildFHSEnv's /etc/profile
# puts that first), so this mixin installs the same sets into `sw` for the
# two cases that are left: the `discord-phoenix-fhs = false` build, which
# takes its plugins from the system, and the desktop session's
# GST_PLUGIN_SYSTEM_PATH_1_0 -- which points at
# /run/current-system/sw/lib/gstreamer-1.0 (mixins/desktop/session.nix) for
# everything the session starts, and is kept, appended, inside the sandbox.
# Whether anything is there should not depend on which browser mixin a host
# happens to have; today only qutebrowser installs them.  The sets are base,
# good, bad and libav, the ones the package itself carries, and they are the
# same store paths qutebrowser's mixin appends, so a host with both installs
# them once.
#
# Settings (hosts/<name>.nix):
#   discord-phoenix-fhs          true (the default): run it in a buildFHSEnv,
#                                a private namespace that looks like an
#                                ordinary Linux system, which is what the
#                                official client expects.  false builds the
#                                lighter autoPatchelfHook version instead.
#   discord-phoenix-experiments  false (the default): the patcher is run with
#                                --no-experiments, leaving Phoenix's
#                                Experiments setting off.  true lets it turn
#                                that setting on.
{ settings, sources, desktop-pkgs, ... }:

let
  p = desktop-pkgs;

  # Built with *our* nixpkgs (`desktop-pkgs`), so no second nixpkgs is
  # fetched: upstream's flake.nix only wires its own in, and the package
  # itself is an ordinary callPackage directory.
  discord-phoenix = p.callPackage (sources.discord-phoenix-nix + "/pkgs/discord-phoenix") {
    patcher = sources.discord-phoenix-patcher;
    useFHSEnv = settings.discord-phoenix-fhs or true;
    withExperiments = settings.discord-phoenix-experiments or false;
  };
in
{
  sw.__input.paths.__append = [ discord-phoenix ] ++ (with p.gst_all_1; [
    gstreamer gst-plugins-base gst-plugins-good gst-plugins-bad gst-libav
  ]);
}
