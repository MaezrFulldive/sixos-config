# wpa_supplicant, controlled by NetworkManager over D-Bus.
{ lib, pkgs, six, targets
, package ? (import ../../../lib/sources.nix).desktop-pkgs.wpa_supplicant
, after ? [ ]    # the D-Bus system bus
}:
six.mkFunnel {
  run = pkgs.writeScript "wpa-supplicant-run" ''
    #!${pkgs.runtimeShell}
    exec 2>&1
    exec ${package}/bin/wpa_supplicant -u
  '';
  passthru.after = after;
}
