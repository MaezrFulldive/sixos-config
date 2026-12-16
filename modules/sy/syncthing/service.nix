# Syncthing, run as a user (not as root, and not per login: it keeps
# syncing while nobody is logged in).  Its settings and keys are in that
# user's ~/.local/state/syncthing; the web page to set it up is
# http://127.0.0.1:8384 (only reachable from the machine itself).
#
# On other distributions this is a systemd user service; sixos has none, so
# it is a system service that drops to the user.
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
  # (--no-restart: s6 restarts it, so no monitor process of its own)
  # /home is on the root filesystem
  passthru.after = [ targets.mounts."" targets.net.iface.lo ];   # lo: its web page is on 127.0.0.1
}
