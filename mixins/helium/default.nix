# Helium: Chromium without Google, and the default browser if it's here. It
# plays DRM streams; the first such site asks to download Widevine. It only
# accepts a Widevine it downloaded itself, so there's nothing to configure
# here.
{ desktop-pkgs, lib, ... }:

{
  sw.__input.paths.__append = [ (import ./package.nix { inherit lib; p = desktop-pkgs; }) ];
}
