# Firefox. It offers to download Widevine the first time a site needs DRM.
{ desktop-pkgs, ... }:

{
  sw.__input.paths.__append = [ desktop-pkgs.firefox ];
}
