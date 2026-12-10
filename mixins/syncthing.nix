# Syncthing: keeps folders in sync between your machines (and phone),
# directly, with no server in between.  It runs as you, from boot.  Set it
# up at http://127.0.0.1:8384 (modules/sy/syncthing).
{ settings, host, desktop-pkgs, ... }:

{
  sw.__input.paths.__append = [ desktop-pkgs.syncthing ];  # `syncthing cli ...`
  targets.syncthing.__assign = host.services.syncthing {
    package = desktop-pkgs.syncthing;
    user = settings.username;
  };
}
