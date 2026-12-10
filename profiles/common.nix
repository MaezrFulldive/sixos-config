# The generic default: what every machine gets, laptop or server.
{ mixins, ... }:

with mixins; [
  base           # users, doas, /etc, the clock, the nix-daemon, sixos-rebuild
  boot-uefi      # GRUB, the kernel and firmware, the root disk
  network        # NetworkManager (nmtui), the D-Bus system bus
  rescue-tools   # git, curl, ssh, w3m, tmux, disk tools ...
]
