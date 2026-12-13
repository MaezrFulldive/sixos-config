# Helium (needs the desktop mixin), the default browser when it's here.  A
# Chromium fork -- private by default, no Google services -- and the browser
# on this site that plays DRM-protected streams (Netflix, Spotify, Disney+,
# Amazon Prime ...).  The package is ./package.nix, upstream's own prebuilt
# release, pinned by hash.
#
# Widevine
# --------
# Helium's Linux builds have Widevine support compiled in, but they ship no
# CDM: Google's library is not redistributable, so Helium fetches it itself,
# the way Firefox does.  The first DRM site asks ("Allow <site> to play
# protected content?"); allowing it downloads the CDM from upstream's
# component server into your profile, and it stays there afterwards.  Say no
# and nothing is downloaded at all.  Afterwards:
#
#   helium://settings/content/protectedContent   per-site, and the switch
#                                                that removes the CDM again
#
# There is deliberately nothing declarative to do here, and nothing unfree
# to allow in lib/sources.nix.  Shipping the CDM from nixpkgs' widevine-cdm
# would not work even so: Helium refuses to load a CDM it did not install
# ("sideloaded CDMs aren't supported" -- helium_widevine_install.cc) and
# wipes that directory unless you have consented, so the one supported way
# in is the prompt.
#
# This replaces what the commented-out firefox mixin is there for.  Both can
# be on at once; Helium is then what opens links (mixins/desktop/session.nix
# picks the browser, Helium first, then Firefox, then qutebrowser).
{ desktop-pkgs, lib, ... }:

{
  sw.__input.paths.__append = [ (import ./package.nix { inherit lib; p = desktop-pkgs; }) ];
}
