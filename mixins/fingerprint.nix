# Log in and unlock the screen with a finger. Enroll it first with
# `fprintd-enroll`. Then leave the password empty, press Enter and touch the
# reader. Your password keeps working.
# Settings:
#   fingerprint-driver  "stock", or "validity" for the ThinkPad X280 and other
#                       Synaptics readers that the normal driver doesn't know
#   fingerprint-debug   log everything to /var/log/fprintd/current (a lot)
# The login screen doesn't wait for fprintd, so a broken reader can't lock you
# out.
{ lib, sources, name, settings, host, pkgs, desktop-pkgs, has-mixin, ... }:

let
  p = desktop-pkgs;
  driver = settings.fingerprint-driver or "stock";

  validity = rec {
    data = p.callPackage "${sources.thinkpadx280-fprintd}/nix/libfprint-validity-data.nix" { };
    # nixpkgs' patches are already in this newer source, except two
    libfprint = (p.callPackage "${sources.thinkpadx280-fprintd}/nix/libfprint-validity.nix" {
      libfprint-validity-data = data;
    }).overrideAttrs { patches = [ ]; };
    fprintd = p.fprintd.override { inherit libfprint; };
  };

  fprintd =
    if driver == "stock" then p.fprintd
    else if driver == "validity" then validity.fprintd
    else throw "hosts/${name}.nix: fingerprint-driver = \"${driver}\": it's \"stock\" or \"validity\"";

  # Enroll your own fingers without a password. Normally polkit checks that
  # you're sitting at the machine, which it can't know without logind.
  rules = p.writeTextDir "share/polkit-1/rules.d/50-sixos-fprintd.rules" ''
    polkit.addRule(function (action, subject) {
      if ((action.id == "net.reactivated.fprint.device.enroll" ||
           action.id == "net.reactivated.fprint.device.verify") &&
          subject.user == "${settings.username}") {
        return polkit.Result.YES;
      }
    });
  '';

  # The password first; if it's empty or wrong, the finger. Keep the rest the
  # same as base/pam-unix.nix.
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

# (a list, because `//` would overwrite `targets` instead of merging it)
[
{
  sw.__input.paths.__append = [ fprintd p.polkit.bin p.polkit.out rules ];

  # polkitd runs as this user, whose name nixpkgs fixes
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

  extra-configuration-links."etc/pam.d/swaylock".__assign = pam-password-then-finger;

  # ly must accept an empty password, or it never asks for the finger. This is
  # safe: the password check still refuses an empty one.
  targets.ly.__input.settings = s: { allow_empty_password = true; } // s;
})
]
