# A PAM service file that checks passwords with pam_unix (/etc/shadow).
# Give it the linux-pam of the same nixpkgs as the program that uses it:
# pkgs.linux-pam for doas, desktop-pkgs.linux-pam for ly.
#
# pam_limits applies etc/security/limits.conf (the realtime audio rlimits
# in mixins/sound.nix).  `conf=` is not optional decoration, and which
# nixpkgs the linux-pam came from decides whether it is needed -- which is
# reason enough to always give it.  Today's nixpkgs builds PAM with its
# sconfigdir *inside the store*, so in desktop-pkgs' pam (1.7.2) the
# built-in default is ${linux-pam}/etc/security/limits.conf: nixpkgs' own
# stock file, which has not one active line.  Reading it is not an error,
# so without `conf=` pam_limits reads that, finds nothing, returns success
# and logs nothing whatsoever -- the limits simply never apply, no matter
# what /etc/security/limits.conf says.  The base nixpkgs' pam (1.6.1, what
# doas gets) still defaults to /etc/security/limits.conf, so the two
# disagree and only `ly` -- the one that matters for a login session -- was
# broken.  (Same class of problem as unix_chkpwd's hardcoded
# /run/wrappers/bin path, which mixins/base handles in the pam-helpers
# target.)
#
# The path has to be the one under /run/current-system, not /etc: files in
# /etc are links a person makes by hand once (docs/configuring.md), and
# this must not depend on whether anyone did.  mixins/base always writes
# the file there, because with `conf=` given explicitly pam_limits treats a
# missing file as PAM_SERVICE_ERR rather than ignoring it -- and `required`
# would then turn that into a machine nobody can log into.
linux-pam: ''
  auth     required ${linux-pam}/lib/security/pam_unix.so
  account  required ${linux-pam}/lib/security/pam_unix.so
  password required ${linux-pam}/lib/security/pam_unix.so sha512
  session  required ${linux-pam}/lib/security/pam_unix.so
  session  required ${linux-pam}/lib/security/pam_limits.so conf=/run/current-system/etc/security/limits.conf
''
