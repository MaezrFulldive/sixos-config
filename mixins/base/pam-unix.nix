# A PAM service file that checks passwords with pam_unix (/etc/shadow).
# Give it the linux-pam of the same nixpkgs as the program that uses it:
# pkgs.linux-pam for doas, desktop-pkgs.linux-pam for ly.
linux-pam: ''
  auth     required ${linux-pam}/lib/security/pam_unix.so
  account  required ${linux-pam}/lib/security/pam_unix.so
  password required ${linux-pam}/lib/security/pam_unix.so sha512
  session  required ${linux-pam}/lib/security/pam_unix.so
  session  required ${linux-pam}/lib/security/pam_limits.so
''
