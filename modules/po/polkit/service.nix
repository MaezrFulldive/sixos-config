# polkit decides what programs on the system bus may do; here, who may enroll
# a fingerprint. Without logind it can't tell who is at the machine, so anyone
# but root needs an explicit rule.
{ pkgs
, six
, targets
, package ? (import ../../../lib/sources.nix).desktop-pkgs.polkit
, after ? [ ]     # the D-Bus system bus
}:

six.mkFunnel {
  run = pkgs.writeScript "polkit-run" ''
    #!${pkgs.runtimeShell}
    exec 2>&1
    exec ${package.out}/lib/polkit-1/polkitd
  '';
  passthru.after = [ targets.mounts."" ] ++ after;
}
