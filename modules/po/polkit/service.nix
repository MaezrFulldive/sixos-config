# polkitd: answers "may this program do that?" for services on the D-Bus
# system bus (here: fprintd, "may this user enroll a fingerprint?").  Its
# rules are in /run/current-system/sw/share/polkit-1/rules.d (nixpkgs'
# polkit looks there) and /etc/polkit-1/rules.d.
#
# It starts as root, takes its D-Bus name and then becomes `polkituser`,
# which must exist (mixins/fingerprint.nix adds it).
#
# Without logind, polkit can't tell whether a user is "at the machine"
# (an active session), so the default `allow_active` permissions never
# apply: root may do anything, everyone else needs a rule.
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
