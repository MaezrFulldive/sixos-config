# Logging in with a fingerprint, at ly, and unlocking the screen with one,
# at swaylock (Super+Shift+X, or when the idle timer locks it): leave the
# password empty, press Enter, then touch the reader (within 10 seconds).
# Typing the password still works as always.
#
# Enroll a finger first (as you; no doas needed):
#
#   fprintd-enroll               # the right index finger; -f left-thumb ...
#   fprintd-verify               # try it
#   fprintd-list $USER           # which fingers are enrolled
#
# Runs fprintd and polkit (modules/fp/fprintd, modules/po/polkit), which
# talk over the D-Bus system bus of the network mixin.
#
# ly is deliberately *not* made to wait for fprintd.  s6-rc dependencies are
# hard ones: if fprintd failed to start, ly would not start either, and there
# is no getty in the live service list to fall back to -- a fingerprint
# daemon must not be able to take the login screen down with it.  It doesn't
# need to wait anyway: at boot dbus, polkit, fprintd and ly all come up
# within the same second, long before ly has drawn its form, and if the
# finger isn't answered the password still is.
#
# Settings (hosts/<name>.nix):
#   fingerprint-driver   "stock" (the default): nixpkgs' libfprint, for the
#                        readers it supports (https://fprint.freedesktop.org/supported-devices.html)
#                        "validity": libfprint with the validity/VCSFW driver,
#                        for the ThinkPad X280 (06cb:009a) and other
#                        Synaptics/Validity readers that stock libfprint
#                        lacks (github.com/MaezrFulldive/thinkpadx280-fprintd,
#                        pinned in pins.json)
#   fingerprint-debug    true: fprintd and the driver log every step to
#                        /var/log/fprintd/current (which data file was
#                        loaded, what the sensor answered, why a match
#                        failed).  Megabytes per attempt; for working out
#                        why verifying fails.
{ lib, sources, name, settings, host, pkgs, desktop-pkgs, has-mixin, ... }:

let
  p = desktop-pkgs;
  driver = settings.fingerprint-driver or "stock";

  validity = rec {
    data = p.callPackage "${sources.thinkpadx280-fprintd}/nix/libfprint-validity-data.nix" { };
    # nixpkgs' libfprint patches (new reader ids) are backports of upstream
    # commits; the driver's newer source has them already, except two
    # FocalTech ids, whose patch doesn't apply to it
    libfprint = (p.callPackage "${sources.thinkpadx280-fprintd}/nix/libfprint-validity.nix" {
      libfprint-validity-data = data;
    }).overrideAttrs { patches = [ ]; };
    fprintd = p.fprintd.override { inherit libfprint; };
  };

  fprintd =
    if driver == "stock" then p.fprintd
    else if driver == "validity" then validity.fprintd
    else throw "hosts/${name}.nix: fingerprint-driver = \"${driver}\": it's \"stock\" or \"validity\"";

  # Let you enroll and check your own fingerprints without typing a
  # password: the default rule only allows that to someone "at the
  # machine", which polkit can't tell without logind.  (Enrolling for
  # another user still takes root: doas fprintd-enroll <user>.)
  rules = p.writeTextDir "share/polkit-1/rules.d/50-sixos-fprintd.rules" ''
    polkit.addRule(function (action, subject) {
      if ((action.id == "net.reactivated.fprint.device.enroll" ||
           action.id == "net.reactivated.fprint.device.verify") &&
          subject.user == "${settings.username}") {
        return polkit.Result.YES;
      }
    });
  '';

  # ly and swaylock: the password first (as before); if it's empty or
  # wrong, the fingerprint.  (Submitting an empty one needs ly's
  # allow_empty_password, which this mixin turns back on -- see below -- and
  # swaylock *without* --ignore-empty-password, which sixos-lock leaves out on
  # a host with this mixin, mixins/desktop/menu.)
  #
  # The rest of the stack is what mixins/base/pam-unix.nix writes, and the
  # two have to stay in step; read it for why pam_limits needs its `conf=`.
  pam-password-then-finger = pkgs.writeText "pam-password-then-finger" ''
    auth     sufficient ${p.linux-pam}/lib/security/pam_unix.so nodelay
    auth     sufficient ${fprintd}/lib/security/pam_fprintd.so timeout=10
    auth     required   ${p.linux-pam}/lib/security/pam_deny.so
    account  required   ${p.linux-pam}/lib/security/pam_unix.so
    password required   ${p.linux-pam}/lib/security/pam_unix.so sha512
    session  required   ${p.linux-pam}/lib/security/pam_unix.so
    session  required   ${p.linux-pam}/lib/security/pam_limits.so conf=/run/current-system/etc/security/limits.conf
  '';
in
assert has-mixin "network" || throw "hosts/${name}.nix: the fingerprint mixin needs the network mixin (for the D-Bus system bus)";

# A list, not `that // lib.optionalAttrs ...`: `//` merges one level deep, so
# a right-hand `targets` replaces the left-hand one whole, taking
# targets.fprintd, targets.polkit and the dbus packages with it.  Each
# element of a list is applied as its own infusion, which merges properly.
[
{
  # fprintd-enroll and friends; fprintd's and polkit's share/polkit-1
  # (the actions, our rule); pkcheck, pkaction
  # (nixpkgs' `polkit` is its bin output; its D-Bus policy and actions
  # are in `out`)
  sw.__input.paths.__append = [ fprintd p.polkit.bin p.polkit.out rules ];

  # polkitd becomes this user (nixpkgs builds it for "polkituser"); site
  # users must have uids from 1000 to 59999
  users.polkituser.__assign = {
    uid = 59001;
    home-directory = "/var/empty";
  };

  targets.dbus.__input.packages.__append = [ fprintd p.polkit.out ];
  targets.polkit.__assign = host.services.polkit {
    package = p.polkit.out;
    after = [ host.targets.dbus ];
  };
  targets.fprintd.__assign = host.services.fprintd {
    package = fprintd;
    after = [ host.targets.dbus host.targets.polkit ];
    debug = settings.fingerprint-debug or false;
  };
}

(lib.optionalAttrs (has-mixin "desktop") {
  extra-configuration-links."etc/pam.d/ly".__assign = pam-password-then-finger;

  # The screen locker (mixins/desktop/default.nix writes a password-only
  # one; this replaces it, same as ly above).  sixos-lock leaves out
  # --ignore-empty-password when this mixin is used, so pressing Enter on an
  # empty field reaches PAM and falls through to the fingerprint exactly as
  # it does at ly.
  extra-configuration-links."etc/pam.d/swaylock".__assign = pam-password-then-finger;

  # Let ly submit an empty password, which is what reaches the fingerprint
  # at all.  ly's own default allows it, but the ly-dm service turns it off
  # (patches/sixos/0004), and with it off pressing Enter on an empty field
  # does nothing whatsoever: ly never calls PAM, so pam_fprintd never runs
  # and the reader never lights up.
  #
  # It does not weaken the password.  An empty one is still handed to
  # pam_unix first (pam-password-then-finger above), which rejects it -- no
  # `nullok`, and both accounts have a real hash in /etc/shadow -- and only
  # then does pam_fprintd get its turn.  Nothing is authorised by the empty
  # password itself; it is only how you tell ly "I'll use the reader".
  #
  # `// s` so a host that sets allow_empty_password in its own ly-settings
  # still wins.
  targets.ly.__input.settings = s: { allow_empty_password = true; } // s;
})
]
