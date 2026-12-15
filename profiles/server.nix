# no screen; log in with ssh
{ mixins, profiles }:

profiles.common ++ (with mixins; [
  sshd           # key logins only
])
