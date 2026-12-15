# Using sixos

[sixos-laptop](https://github.com/MaezrFulldive/sixos-laptop) covers
installing. These pages cover living with the result:

| page | read it when |
| --- | --- |
| [User guide](user-guide.md) | you are new here: installing, the first ten minutes, the keys, changing and updating the system |
| [Configuring a machine](configuring.md) | you want to add a program, change a setting, update, look at a service or its logs, roll back |
| [Hosts and mixins](mixins.md) | you want to know what a host file is made of, or write a mixin of your own |
| [Every mixin, in detail](mixins-reference.md) | you want to look one up: its settings and their defaults, the services it starts, what it needs |
| [Several machines](multiple-machines.md) | you want a second laptop or a desktop in this repository, with shared settings |
| [Services, and what to do without systemd](services.md) | a program needs a daemon, or expects systemd, logind, udev or D-Bus |
| [sixos for NixOS users](sixos-for-nixos-users.md) | you know NixOS and want to know what's different: no modules, *infusions* instead; hosts, services, targets |
| [Roadmap](roadmap.md) | you want to know what's planned and why: the WireGuard hub, servers onto sixos, project sync, live dotfiles |

The short version:

```sh
vim /etc/sixos/hosts/slave1.nix           # change something
sixos-rebuild switch                      # build it, switch to it, boot it from now on
sixos-rebuild switch --update             # pull the newest commits first
```
