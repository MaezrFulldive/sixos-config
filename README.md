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

**Function and taste are kept apart.** Everything that makes a machine work
-- the boot, the network, the services, the desktop, which programs are
installed -- is in the ordinary mixins and profiles. Everything that is
merely how *I* like it -- my configuration files, my prompt, my
keybindings, my login screen -- is `profiles.personal`, which my hosts list
last. Want these programs and none of my defaults? Drop that one name from
your host file: the machine still builds, boots, logs in and runs the same
programs, each with its own defaults instead of mine
([docs/mixins.md](docs/mixins.md#function-and-taste)).

## Layout

| | |
| --- | --- |
| [`hosts/`](hosts) | one file per machine, named after it: its settings and its list of mixins. `slave1` (ThinkPad X280, programming and art), `falcon` (ThinkPad Yoga 260, art) |
| [`mixins/`](mixins) | the pieces machines are made of: `base`, `boot-uefi`, `network`, `rescue-tools`, `desktop`, `touchscreen`, `helium`, `firefox`, `qutebrowser`, `apps`, `discord`, `discord-phoenix`, `syncthing`, `dev`, `zsh`, `art`, `fingerprint`, `sshd`, and `personal` (my defaults) ([docs/mixins.md](docs/mixins.md)) |
| [`dotfiles/`](dotfiles) | my helix, foot, mango, mako and zsh configs, linked into `~/.config` by the `dotfiles` mixin (taste: `profiles.personal`) |
| [`profiles/`](profiles) | lists of mixins that machines share: `common` (every machine), `server`, `laptop` (the desktop, the touchscreen and the fingerprint reader), `personal` (my files and my defaults -- the one to leave out) |
| [`modules/`](modules) | services of our own, next to sixos's: NetworkManager, wpa_supplicant, the D-Bus system bus, polkit, fprintd, Syncthing, earlyoom ([docs/services.md](docs/services.md)) |
| [`site/`](site) | what sixos reads besides the hosts: `overlay.nix` (every machine at once), `globals.nix`, `subnets.nix`, `tags.nix` |
| [`pins.json`](pins.json) | every external source: which sixos, which nixpkgs, which Claude Code, and the repositories that package a program of their own (the fingerprint driver, Septabee, Discord Phoenix), updated weekly (below) |
| [`patches/sixos/`](patches/sixos) | our changes to sixos, applied to the pinned upstream at build time |
| [`default.nix`](default.nix), [`lib/`](lib) | the glue: `nix-build -A hosts.<name>.configuration` builds a machine |

A host:

```nix
# hosts/slave1.nix
{ mixins, profiles, ... }:

{
  settings = {
    username = "maezr";
    root-disk-modules = [ "nvme" ];
    fingerprint-driver = "validity";
    # packages = pkgs: with pkgs; [ thunderbird ];
  };

  # the laptop profile (the generic default, the desktop, the touchscreen,
  # the fingerprint reader, browsers, apps, Syncthing), then what only this
  # machine has, then my own files and defaults -- taste last
  mixins = profiles.laptop ++ (with mixins; [ dev zsh art ]) ++ profiles.personal;
}
```

## Using it

On a machine:

```sh
vim /etc/sixos/hosts/slave1.nix          # change something
sixos-rebuild switch                     # build it, switch to it, boot it from now on
sixos-rebuild switch --update            # git pull first: new pins, changes from other machines
```

Anywhere with Nix, to build a machine without installing it:

```sh
nix-build -A hosts.slave1.configuration
```

New here? Start with the [user guide](docs/user-guide.md).

The [docs](docs/README.md) cover the rest: [configuring a machine](docs/configuring.md),
[hosts and mixins](docs/mixins.md) (and [every mixin in
detail](docs/mixins-reference.md)), [several machines](docs/multiple-machines.md),
[services without systemd](docs/services.md), and
[sixos for NixOS users](docs/sixos-for-nixos-users.md).

## How it stays up to date

Every URL, revision and hash lives in [`pins.json`](pins.json). Currently
pinned:

<!-- pins:begin -->
| what | from | pinned revision |
| ---- | ---- | --------------- |
| sixos | [codeberg.org/amjoseph/sixos](https://codeberg.org/amjoseph/sixos) `master` | [`26c564b4b4c1`](https://codeberg.org/amjoseph/sixos/commit/26c564b4b4c1957259b065636e71f4ef87da0295) |
| kernel, firmware, ly, mango, desktop | nixpkgs `nixos-unstable` | [`a349d4b3ce42`](https://github.com/NixOS/nixpkgs/commit/a349d4b3ce421fa2a68b233bf13609665ebf0884) |
| base system (s6, busybox, doas, nix) | nixpkgs, as pinned by sixos | [`38edd08881ce`](https://github.com/NixOS/nixpkgs/commit/38edd08881ce4dc24056eec173b43587a93c990f) |
| Claude Code (mixins/dev.nix) | [downloads.claude.ai](https://downloads.claude.ai/claude-code-releases/2.1.347/manifest.zst.json) `latest` | `2.1.347` |
| fingerprint driver (mixins/fingerprint.nix) | [github.com/MaezrFulldive/thinkpadx280-fprintd](https://github.com/MaezrFulldive/thinkpadx280-fprintd) `main` | [`9d8a7c8ee39e`](https://github.com/MaezrFulldive/thinkpadx280-fprintd/commit/9d8a7c8ee39ed2c94eac4cd098a5163885d31090) |
| Septabee (mixins/art/default.nix) | [github.com/MaezrFulldive/septabee-nix](https://github.com/MaezrFulldive/septabee-nix) `main` | [`4598ad0e908f`](https://github.com/MaezrFulldive/septabee-nix/commit/4598ad0e908f199dd90b80d0078f252d92e43bfa) |
| Discord Phoenix (mixins/discord-phoenix.nix) | [github.com/Nishimara/nix-discord-phoenix-patched](https://github.com/Nishimara/nix-discord-phoenix-patched) `main` | [`26f466bed518`](https://github.com/Nishimara/nix-discord-phoenix-patched/commit/26f466bed5184ef92f1da44a45e8a962cdf0011e) |
| DiscordPhoenixPatcher (mixins/discord-phoenix.nix) | [github.com/Vendicated/DiscordPhoenixPatcher](https://github.com/Vendicated/DiscordPhoenixPatcher) `main` | [`7c23b6f90895`](https://github.com/Vendicated/DiscordPhoenixPatcher/commit/7c23b6f9089541c945c53e6f17e3625af518eba9) |
| zsh-helix-mode (mixins/personal.nix) | [github.com/Multirious/zsh-helix-mode](https://github.com/Multirious/zsh-helix-mode) `main` | [`e8d4940588f9`](https://github.com/Multirious/zsh-helix-mode/commit/e8d4940588f9809ab5658aa7c9c664921d547879) |
<!-- pins:end -->

- **Every Monday** the [update workflow](.github/workflows/update.yml) moves
  the pins to the newest sixos commit, the newest commit of the NixOS
  release and the newest Claude Code release
  ([`scripts/update-pins.py`](scripts/update-pins.py)), then runs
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
6. `0006`: `activate` starts the services a configuration adds. Upstream
   only runs `s6-rc-update`, which converts the live database -- restarting
   what changed and stopping what is gone -- but never starts a new service,
   so adding one to a machine did nothing until its next boot.
7. `0007`: the initrd's contents can be overridden, so a machine carries
   only the modules it needs and doesn't sleep five seconds at every boot.
8. `0010`: a `boot.timezone` option. Upstream runs every service on Arizona
   time.

## License

GPL-3.0 ([COPYING](COPYING)), like sixos.
