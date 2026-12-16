# PAM: check the password against /etc/shadow. Pass the linux-pam from the
# same nixpkgs as the program that uses this.
# `conf=` is needed because nixpkgs' newer PAM otherwise reads an empty
# limits.conf from its own store path, and realtime audio quietly stops
# working. The file must exist, or nobody can log in; mixins/base makes sure.
linux-pam: ''
  auth     required ${linux-pam}/lib/security/pam_unix.so
  account  required ${linux-pam}/lib/security/pam_unix.so
  password required ${linux-pam}/lib/security/pam_unix.so sha512
  session  required ${linux-pam}/lib/security/pam_unix.so
  session  required ${linux-pam}/lib/security/pam_limits.so conf=/run/current-system/etc/security/limits.conf
''
