# Firefox (needs the desktop mixin), the default browser when it's here.  It
# plays DRM-protected streams (Netflix, Spotify, Disney+ ...): the first such
# site asks to enable DRM, and Firefox downloads Google's Widevine by itself.
{ desktop-pkgs, ... }:

{
  sw.__input.paths.__append = [ desktop-pkgs.firefox ];
}
