# KeePassXC: your passwords, and the keyring other programs store theirs in.
# Without it the desktop has no keyring.
{ desktop-pkgs, ... }:

{
  sw.__input.paths.__append = with desktop-pkgs; [
    keepassxc
  ];
}
