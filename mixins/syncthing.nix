# Syncthing, running as you from boot. Set it up at http://127.0.0.1:8384.
{ settings, host, desktop-pkgs, ... }:

{
  sw.__input.paths.__append = [ desktop-pkgs.syncthing ];  # `syncthing cli ...`
  targets.syncthing.__assign = host.services.syncthing {
    package = desktop-pkgs.syncthing;
    user = settings.username;
  };
}
