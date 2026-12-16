# Log in as root from another machine, with a key only
# (/root/.ssh/authorized_keys). Compiles its own openssh.
{ host, ... }:

{
  targets.sshd.__assign = host.services.sshd {
    extraConfig = ''
      PasswordAuthentication no
    '';
  };
}
