# How it works

For the curious, for NixOS users, and for whoever has to fix it.

## The idea

NixOS is built around systemd. [sixos](https://codeberg.org/amjoseph/sixos)
uses the same packages and the same way of building a system, but starts it
with [s6](https://skarnet.org/software/s6/), a set of small programs that each
do one job. This repository adds what a laptop needs on top of that.

`default.nix` downloads sixos and nixpkgs at the versions in `pins.json`,
applies our patches, and builds each file in `hosts/` into a complete system.

| | |
| --- | --- |
| `hosts/` | one file per machine |
| `mixins/`, `profiles/` | the pieces, and lists of them |
| `modules/` | background services |
| `dotfiles/` | my config files |
| `patches/` | our changes to sixos, instantmenu and a portal |
| `lib/`, `site/` | the glue |
| `pins.json` | every version we download |

There are two nixpkgs. The base (s6, busybox, doas) comes from the older one
that sixos is tested with. Everything else comes from a current one.

## If you know NixOS

| NixOS | here |
| --- | --- |
| systemd | s6 and s6-rc |
| `configuration.nix` | `hosts/<name>.nix` |
| modules, options, `mkIf`, `mkForce` | [mixins](configuring.md#writing-a-mixin) and plain Nix; the last one wins |
| `services.foo.enable = true` | `targets.foo.__assign = host.services.foo { }` |
| `environment.systemPackages` | the `packages` setting |
| `nixos-rebuild switch` | `sixos-rebuild switch` |
| channels | `pins.json` |
| a boot menu full of generations | two entries: the current system and the previous one |
| `sudo` | `doas` |
| `systemctl status foo` | `doas s6-svstat /run/service/foo` |
| `systemctl restart foo` | `doas s6-svc -r /run/service/foo` |
| `systemctl start`, `stop` | `doas s6-rc -u change foo`, `doas s6-rc -d change foo` |
| `journalctl -u foo` | `s6-tai64nlocal < /var/log/foo/current` |

## What replaces the rest of systemd

Some programs expect more from systemd than starting things.

| they expect | here |
| --- | --- |
| logind | seatd. Programs that insist on logind, like GNOME and Plasma, don't work |
| udev | mdevd, and libudev-zero for programs that ask udev about devices. udev rules do nothing |
| user services | the `session-commands` setting |
| D-Bus starting system services | nothing: each one needs a service file |
| polkit asking for a password | only KeePassXC asking for your finger (`mixins/fingerprint.nix`); otherwise use `doas` |
| timers | a service that loops |
| `/usr/bin/foo` | doesn't exist, as on NixOS; use `steam-run` or `appimage-run` |

If a program doesn't start, run it in a terminal and read the first error. It
usually names the missing piece.

## Starting up

1. GRUB loads the kernel and a 2 MB initrd, which only contains the drivers
   for the disk.
2. The keyboard, clock and graphics drivers load, and ly shows the login
   screen.
3. The other devices come up while you type your password.
4. ly starts `mango-session`, which waits until the hardware is ready and then
   starts sound, the keyring and the desktop.

`sixos-rebuild switch` starts new services and stops removed ones. A service
that only changed keeps running the old version until you restart it or
reboot, so your session survives. If ly itself changes, it restarts and your
session ends; use `sixos-rebuild boot` when you have work open.

## Updates

Every Monday, GitHub moves `pins.json` to the newest versions. It then builds
every host, installs a machine in a virtual machine, boots it and checks over
70 things, from passwords to sound. If they all pass, the update goes to
`main`. If not, an issue is opened and `main` stays as it was.

To run the same test yourself, with a clone of
[sixos-laptop](https://github.com/MaezrFulldive/sixos-laptop) next to this
one: `nix-build ../sixos-laptop/tests -A all --arg config ./.`

## Our patches to sixos

| patch | why |
| --- | --- |
| 0001 | the console asks for a password instead of giving out a root shell |
| 0002 | use NixOS's ready-made kernel instead of compiling one |
| 0003 | `poweroff` turns the machine off; it used to reboot |
| 0004 | the ly login screen |
| 0005 | a mirror for a source that was deleted from GitHub |
| 0006 | a switch also starts newly added services |
| 0007 | a small initrd, and no fixed 5-second wait |
| 0008 | find devices faster at boot |
| 0009 | set the clock before all devices are up, so the login screen comes sooner |
| 0010 | a timezone setting; it was always Arizona |

If sixos changes so much that a patch no longer fits, the build fails and the
weekly update stops there.

## Known problems

- **"/setup: No such file or directory" during a build:** the running
  nix-daemon is too old. Build once as root with a newer Nix, then reboot:
  ```sh
  nix=$(nix-build /etc/sixos -A sources.desktop-pkgs.nix --no-out-link)
  system=$(doas "$nix/bin/nix-build" /etc/sixos -A "hosts.$(hostname).configuration" --no-out-link)
  doas "$system/bin/nextboot"
  ```
- **"Failed to get name" over and over in a service's log:** the D-Bus system
  bus doesn't know the service yet. `doas s6-svc -r /run/service/dbus`.
- **The keyring:** KeePassXC turns off its own `FdoSecrets/Enabled` setting if
  two copies start. Logging out and in puts it back.
