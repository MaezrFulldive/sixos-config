# fprintd: the fingerprint reader, on the D-Bus system bus.  pam_fprintd
# (a login screen, doas ...) and the fprintd-* commands talk to it.
# Fingerprints are stored in /var/lib/fprint.
#
# On other distributions D-Bus starts it on demand and it exits when idle;
# here it runs all the time (--no-timeout).
{ pkgs
, six
, targets
, package ? (import ../../../lib/sources.nix).desktop-pkgs.fprintd
, after ? [ ]     # the D-Bus system bus and polkit
}:

let
  # nixpkgs' libfprint looks for USB devices through systemd's libudev,
  # which only reports devices udevd has seen; sixos runs mdevd.  The same
  # drop-in as for mango (mixins/desktop/session.nix).
  libudev-zero = (import ../../../lib/sources.nix).desktop-pkgs.libudev-zero;
in
six.mkFunnel {
  run = pkgs.writeScript "fprintd-run" ''
    #!${pkgs.runtimeShell}
    exec 2>&1
    ${pkgs.busybox}/bin/mkdir -p -m 0700 /var/lib/fprint
    export LD_LIBRARY_PATH=${libudev-zero}/lib
    exec ${package}/libexec/fprintd --no-timeout
  '';
  passthru.after = [ targets.mounts."" ] ++ after;
}
