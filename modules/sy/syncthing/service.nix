# Syncthing, running as one user from boot. Its settings are in that user's
# ~/.local/state/syncthing.
{ pkgs
, six
, targets
, package ? (import ../../../lib/sources.nix).desktop-pkgs.syncthing
, user                    # who it runs as, e.g. "me"
, home ? "/home/${user}"
, extra-args ? [ ]
}:

six.mkFunnel {
  run = pkgs.writeScript "syncthing-run" ''
    #!${pkgs.runtimeShell}
    exec 2>&1
    export HOME=${home} USER=${user}
    cd ${home} || exit 1
    exec ${pkgs.s6}/bin/s6-setuidgid ${user} \
      ${package}/bin/syncthing serve --no-browser --no-restart ${toString extra-args}
  '';
  passthru.after = [ targets.mounts."" targets.net.iface.lo ];   # lo: its web page is on 127.0.0.1
}
