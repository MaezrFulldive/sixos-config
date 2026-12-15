# Discord. In no profile, because it isn't free software.
{ desktop-pkgs, ... }:

{
  sw.__input.paths.__append = [ desktop-pkgs.discord ];
}
