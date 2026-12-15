# fprintd: the fingerprint reader, on the D-Bus system bus.  pam_fprintd
# (a login screen, doas ...) and the fprintd-* commands talk to it.
# Fingerprints are stored in /var/lib/fprint.
#
# On other distributions D-Bus starts it on demand and it exits when idle;
# here it runs all the time (--no-timeout).
#
# `debug = true` (the fingerprint-debug setting) makes the driver log every
# step -- which data file it loaded, what the sensor answered, why a match
# failed.  It is noisy (megabytes per attempt), so it is off by default.
{ lib
, pkgs
, six
, targets
, package ? (import ../../../lib/sources.nix).desktop-pkgs.fprintd
, after ? [ ]     # the D-Bus system bus and polkit
, debug ? false   # log every step of the driver to /var/log/fprintd/current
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
    # G_MESSAGES_DEBUG: fprintd's g_debug; LIBFPRINT_DEBUG: the driver's
    # fp_dbg, which is where it says what the sensor answered.  Kept on one
    # line: a multi-line interpolation at column 0 would cancel the stripping
    # of this string's indentation and leave the #! line indented, which is
    # no longer a shebang.
    ${lib.optionalString debug "export G_MESSAGES_DEBUG=all LIBFPRINT_DEBUG=3"}
    exec ${package}/libexec/fprintd --no-timeout
  '';
  # coldplug: fprintd looks for the reader when it starts
  passthru.after = [ targets.mounts."" targets.global.coldplug ] ++ after;
}
