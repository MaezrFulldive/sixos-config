# A machine without a screen: the generic default plus sshd, to log in and
# push updates from another machine (docs/multiple-machines.md).  It boots to
# a text login on tty1.
{ mixins, profiles }:

profiles.common ++ (with mixins; [
  sshd           # key logins only
])
