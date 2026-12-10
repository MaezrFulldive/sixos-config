# sshd, so another machine can log in as root (with the key given to the
# installer's --ssh-key, in /root/.ssh/authorized_keys) and push updates
# (docs/multiple-machines.md).  Key logins only, never passwords.  It adds
# one package to compile: sixos's sshd service builds its own openssh.
{ host, ... }:

{
  targets.sshd.__assign = host.services.sshd {
    extraConfig = ''
      PasswordAuthentication no
    '';
  };
}
