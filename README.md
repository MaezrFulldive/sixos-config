# sixos-config

[![Test](https://github.com/MaezrFulldive/sixos-config/actions/workflows/test.yml/badge.svg)](https://github.com/MaezrFulldive/sixos-config/actions/workflows/test.yml)
[![Update pins](https://github.com/MaezrFulldive/sixos-config/actions/workflows/update.yml/badge.svg)](https://github.com/MaezrFulldive/sixos-config/actions/workflows/update.yml)

The configuration of my [sixos](https://codeberg.org/amjoseph/sixos)
machines (sixos is a Nix-based OS that uses s6 instead of systemd). It is
cloned to `/etc/sixos` on each of them, like `/etc/nixos` on NixOS, and has
everything that makes up a system: the hosts, the mixins they are made of,
our own services, the pinned sixos and nixpkgs, and our patches to sixos.

Installing is [sixos-laptop](https://github.com/MaezrFulldive/sixos-laptop)'s
job: its installer clones this repository onto the new disk as `/etc/sixos`
and builds the host from it.

## Layout

| | |
| --- | --- |
| [`hosts/`](hosts) | one file per machine, named after it: its settings and its list of mixins |
| [`mixins/`](mixins) | the pieces machines are made of: `base`, `boot-uefi`, `network`, `rescue-tools`, `desktop`, `firefox`, `qutebrowser`, `sshd` ([docs/mixins.md](docs/mixins.md)) |
| [`modules/`](modules) | services of our own, next to sixos's: NetworkManager, wpa_supplicant, the D-Bus system bus, earlyoom ([docs/services.md](docs/services.md)) |
| [`site/`](site) | what sixos reads besides the hosts: `overlay.nix` (every machine at once), `globals.nix`, `subnets.nix`, `tags.nix` |
| [`pins.json`](pins.json) | which sixos and nixpkgs, updated weekly (below) |
| [`patches/sixos/`](patches/sixos) | our changes to sixos, applied to the pinned upstream at build time |
| [`default.nix`](default.nix), [`lib/`](lib) | the glue: `nix-build -A hosts.<name>.configuration` builds a machine |

A host:

```nix
# hosts/laptop.nix
{ mixins, ... }:

{
  settings = {
    username = "maezr";
    root-disk-modules = [ "nvme" ];
    # packages = pkgs: with pkgs; [ thunderbird ];
  };

  mixins = with mixins; [ base boot-uefi network rescue-tools desktop firefox qutebrowser ];
}
```

## Using it

On a machine:

```sh
doas vim /etc/sixos/hosts/laptop.nix     # change something
sixos-rebuild switch                     # build it, switch to it, boot it from now on
sixos-rebuild switch --update            # git pull first: new pins, changes from other machines
```

Anywhere with Nix, to build a machine without installing it:

```sh
nix-build -A hosts.laptop.configuration
```

The [docs](docs/README.md) cover the rest: [configuring a machine](docs/configuring.md),
[hosts and mixins](docs/mixins.md), [several machines](docs/multiple-machines.md),
[services without systemd](docs/services.md), and
[sixos for NixOS users](docs/sixos-for-nixos-users.md).

## How it stays up to date

Every URL, revision and hash lives in [`pins.json`](pins.json). Currently
pinned:

<!-- pins:begin -->
| what | from | pinned revision |
| ---- | ---- | --------------- |
| sixos | [codeberg.org/amjoseph/sixos](https://codeberg.org/amjoseph/sixos) `master` | [`26c564b4b4c1`](https://codeberg.org/amjoseph/sixos/commit/26c564b4b4c1957259b065636e71f4ef87da0295) |
| kernel, firmware, ly, mango, desktop | nixpkgs `nixos-26.05` | [`0dc498bfe49b`](https://github.com/NixOS/nixpkgs/commit/0dc498bfe49baeb18b0f9891e800b53bb2603193) |
| base system (s6, busybox, doas, nix) | nixpkgs, as pinned by sixos | [`38edd08881ce`](https://github.com/NixOS/nixpkgs/commit/38edd08881ce4dc24056eec173b43587a93c990f) |
<!-- pins:end -->

- **Every Monday** the [update workflow](.github/workflows/update.yml) moves
  the pins to the newest sixos commit and the newest commit of the NixOS
  release ([`scripts/update-pins.py`](scripts/update-pins.py)), then runs
  the full test. It pushes the update (and this table) to `main` **only if
  the test passes**; otherwise it opens an issue and `main` keeps the last
  working versions. When a new NixOS release comes out, it opens a pull
  request for you to review instead of switching on its own.
- **Every push and pull request** runs the [test workflow](.github/workflows/test.yml):
  every host in `hosts/` must build, and sixos-laptop's VM test installs a
  test machine made of these mixins with the installer, boots it with UEFI
  and checks it (logins, doas, NetworkManager, ly and mango, sound,
  switching to a changed configuration, poweroff). The same test runs
  locally, from a clone of sixos-laptop next to this one:
  `nix-build ../sixos-laptop/tests -A all --arg config ./.`
- The changes this setup needs in sixos are kept as small patches in
  [`patches/sixos/`](patches/sixos). If upstream changes so much that one
  stops applying, the test fails and nothing is updated.

## The patches to sixos

1. `0001`: a `boot.console-autologin` option. Upstream gives a root shell
   with no password on the console; with `false` it asks for a user name and
   password.
2. `0002`: the x86 tag only changes the kernel config of sixos's own kernel,
   so a stock NixOS kernel comes prebuilt from the binary cache instead of
   being recompiled.
3. `0003`: `poweroff` no longer reboots (the shutdown script ended with a
   forced `reboot`).
4. `0004`: the `ly-dm` service (the ly display manager). It waits for the
   GPU driver before drawing, so the driver taking over the screen doesn't
   leave ly half-drawn.
5. `0005`: downloads `mdev-like-a-boss` from a mirror. Its original GitHub
   repository was deleted, which breaks every sixos build; the hash pins the
   exact same contents.

## License

GPL-3.0 ([COPYING](COPYING)), like sixos.
