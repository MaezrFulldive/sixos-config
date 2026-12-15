# Every mixin, in detail

One section per mixin: what it sets up, every setting it reads and its
default, the targets (services) it starts, the files it puts in `/etc`, and
what it needs from the other mixins.

What a host file is, how to write a mixin of your own, and what the profiles
are: [mixins.md](mixins.md). This page is the reference for the ones that are
[already here](../mixins).

## Every setting

All of them are optional except `username`, and they all go in the
`settings` of a host file ([`hosts/slave1.nix`](../hosts/slave1.nix)).

| setting | read by | default | what it is |
| --- | --- | --- | --- |
| `username` | `base`, `desktop`, `dotfiles`, `syncthing`, `fingerprint` | **required** | your user name; the account it makes, and who the desktop logs in |
| `uid` | `base`, `desktop` | `1000` | your user id (and `/run/user/<uid>`) |
| `packages` | `base` | `pkgs: [ ]` | more programs: `pkgs: with pkgs; [ bat yazi ]` |
| `locale` | `base`, `desktop` | `"en_US.UTF-8"` | `LANG`; the only locale built into the system |
| `timezone` | `base`, `desktop` | `"UTC"` | a name from the tz database, `"Europe/Berlin"`; a misspelled one fails the build |
| `keyboard-layout`, `keyboard-variant` | `base`, `desktop` | `"us"`, none | the desktop's keyboard, in xkb's names: `"de"`, `"nodeadkeys"`. A `~/.config/mango/config.conf` that sets `xkb_rules_layout` after its `source=` line wins |
| `console-keymap` | `base`, `desktop` | the one like `keyboard-layout` | the login screen's and the console's keyboard, in kbd's names: `"de-latin1-nodeadkeys"` |
| `root-disk-modules` | `boot-uefi` | `[ "nvme" ]` | kernel modules the initrd loads to find the root disk; SATA: `[ "ahci" "sd_mod" ]` |
| `console` | `boot-uefi` | `tty2` with `desktop`, else `tty1` | where kernel messages and the rescue `login:` go: `{ device = "tty2"; }` |
| `networkmanager-settings` | `network` | `{ }` | extra `NetworkManager.conf`, e.g. `{ main.dns = "none"; }` |
| `ignored-sound-cards` | `sound` | `[ "pcsp" ]` | sound cards to keep out of the sound graph, named as `/proc/asound/cards` lists them; the PC speaker (`pcsp`) is a real ALSA card and would turn up as a second sink that beeps, so it is ignored by default |
| `session-commands` | `desktop` | `[ ]` | programs started with your session, stopped with it: `[ "waybar" ]` |
| `ly-settings` | `desktop`, `personal` | `{ }` | extra `/etc/ly/config.ini`; wins over the `personal` look |
| `menu-laptop` | `desktop` | `true` | include the menu utilities only a laptop wants (the power profiles); `false` on a machine with no battery (see [the menu](#the-menu)) |
| `menu-idle` | `desktop` | `{ lock = 10; screen-off = 12; }` | minutes before the screen locks and before the screens turn off; `0` turns one of them off |
| `menu-keepassxc-database` | `desktop` | `null`: the first `.kdbx` under your home directory | which database `sixos-pass` opens |
| `touchscreen-keyboard` | `touchscreen` | `{ }`: wvkbd's own size, the full width of the screen | the on-screen keyboard, for the screen it is drawn on: `{ side-margin = 165; height = 240; font = "Iosevka 18"; }` (see [below](#touchscreen)) |
| `touchscreen-corner-size` | `touchscreen` | `44` | how many pixels square the top-left corner key is |
| `dotfiles` | `dotfiles` | you get every directory in `dotfiles/`, root gets `helix` | which programs' files each user gets: `{ me = [ "helix" "foot" ]; root = [ "helix" ]; }` |
| `dotfiles-live` | `dotfiles` | `[ ]` | which of your dotfiles are edited live, from the clone at `/etc/sixos` instead of from the generation: `[ "zsh" ]` (see [below](#dotfiles)) |
| `zsh-login-shell` | `zsh` | `true` | whether zsh is your login shell; `false` installs it without changing `/etc/passwd` |
| `fingerprint-driver` | `fingerprint` | `"stock"` | `"stock"` or `"validity"` (see [below](#fingerprint)) |
| `septabee-variant` | `art` | `"linux-offline"` | which of upstream's two Septabee builds: `"linux-offline"` (everything included) or `"linux"` (smaller, downloads the rest on first run) |
| `discord-phoenix-fhs` | `discord-phoenix` | `true` | whether Discord Phoenix runs in a `buildFHSEnv` sandbox (what the official client expects); `false` builds the lighter `autoPatchelfHook` version (see [below](#discord-phoenix)) |
| `discord-phoenix-experiments` | `discord-phoenix` | `false` | whether the patcher also turns on Phoenix's Experiments setting |

The defaults of the three that several mixins share (`uid`, `packages`,
`session-commands`) are in [`lib/make-host.nix`](../lib/make-host.nix); the
rest are read with `or` by the one mixin that uses them. Two of them check
what they are given, since a misspelled *attribute* of a settings attrset
would otherwise be silent: `touchscreen-keyboard` and `menu-idle`.

There is no type checking. A setting no mixin reads is simply ignored, so a
typo is silent — unlike a misspelled *attribute* of a host file (only
`settings` and `mixins` are allowed), which is an error.

## Every target

Each one is started at boot, and is what `s6-svstat`, `s6-rc` and
`/var/log/<name>/` call it ([configuring.md](configuring.md#services)).

Four of them are also re-run by every `sixos-rebuild switch` — `dotfiles`,
`etc-ssl`, `xdg-etc` and `zsh-etc`, the ones whose work is outside the store.
They say so themselves, with an `etc/redo-on-switch/<name>` file in the
generation that [`sixos-rebuild`](../mixins/base/sixos-rebuild.nix) looks
for; mark a oneshot of your own the same way if it makes a link somewhere,
but only if it is safe to repeat and nothing depends on it
([configuring.md](configuring.md#services)).

| mixin | targets |
| --- | --- |
| `base` | `chrony` `zram` `pam-helpers` `etc-ssl` `nix-daemon` `sixos-config-owner` (and it **removes** sixos's default `sshd`) |
| `boot-uefi` | `esp-modules` |
| `network` | `dbus` `wpa-supplicant` `networkmanager` (and it **removes** sixos's default `dnscache`) |
| `sound` | `sound-cards` |
| `desktop` | `seatd` `run-user` `ly` `xdg-etc` `backlight` `power-profile` (with `menu-laptop`) |
| `touchscreen` | none: programs and one `/etc/mango` file; everything of its own is started by mango, not by s6 |
| `dotfiles` | `dotfiles` |
| `zsh` | `zsh-etc` |
| `personal` | none: one program and ly's look (it changes `ly`) |
| `fingerprint` | `polkit` `fprintd` (and it adds to `dbus`) |
| `syncthing` | `syncthing` |
| `sshd` | `sshd` |
| `rescue-tools`, `helium`, `firefox`, `qutebrowser`, `apps`, `discord`, `dev`, `art` | none: programs only |

## Order

Mixins are applied in the order of the host's list and the last write wins
([mixins.md](mixins.md#order)), so a mixin that *changes* what another one
made has to come after it:

| mixin | after | because |
| --- | --- | --- |
| `base` | nothing — **it is first** | it creates `pkgs` and `sw`, which every other mixin appends to |
| `personal` | `desktop` | it changes `targets.ly`'s settings (the login screen's look) |
| `zsh` | `base` | it replaces your `users.<you>.shell`, which `base` sets to bash |
| `personal` | — | not an order constraint but a `has-mixin` one: it installs the Helix keys only on a host whose shell is zsh |
| `fingerprint` | `network` | it adds fprintd and polkit to `targets.dbus`, which `network` creates |
| `fingerprint` | `desktop` | it replaces `/etc/pam.d/ly` with one that accepts a finger |

Nothing else has an order constraint. In particular `has-mixin` looks at the
whole list, not at what came before, so `firefox`, `qutebrowser`, `sound`,
`touchscreen` and `desktop` can be in any order: `desktop` sees the browser,
adds the `source=` line for the touchscreen's mango settings, and waits for
`sound-cards`, whichever way round they are listed. (`touchscreen` does need
`desktop` to be in the list at all, and says so with an assertion.)

The profiles already satisfy all of this, and a host file adds its own
mixins after the profile, which is the right end.

---

## `base`

[`mixins/base/default.nix`](../mixins/base/default.nix) ·
**first in every host's list**

What makes the machine a machine. Nothing else works without it: it is what
creates `pkgs` and `sw`.

**Package sets.** `pkgs` is the nixpkgs sixos is pinned to, with sixos's
overlays — the base system (busybox, s6, doas, nix, bash) comes from it.
One package is taken from an unpatched nixpkgs instead:
`busybox-sandbox-shell`, which Nix embeds as its build sandbox's `/bin/sh`.
With sixos's patched busybox in there, every `nix` would have to be
recompiled; with the stock one it comes from `cache.nixos.org`.

**`sw`** is the `buildEnv` that becomes `/run/current-system/sw`, i.e.
`$PATH`. It holds `vim less iproute2 wget procps` (from `desktop-pkgs`,
*before* busybox, so they win over busybox's smaller versions of the same
commands), then `busybox s6 s6-rc doas nix bashInteractive`, `sixos-rebuild`,
`chrony` (for `chronyc tracking`), and your `packages`. Collisions are
ignored, first path wins. Other mixins add to it with
`sw.__input.paths.__append`.

**Files in `/etc`** (as links into `/run/current-system/etc`, so they change
with the system):

| file | what it is |
| --- | --- |
| `pam.d/doas` | passwords from `/etc/shadow` (`pam_unix`) |
| `pam.d/other` | `pam_deny`: anything without a PAM file of its own is refused |
| `security/limits.conf` | empty here. Every PAM stack ends in `pam_limits` with an explicit `conf=` pointing at this path, and a `conf=` file that isn't there fails the session, so it exists on every host whether or not anything sets limits. [`sound`](#sound) replaces it with the realtime audio rlimits |
| `profile` | `PATH` (`/run/six/bin` first — that's where the setuid `doas` is), `XDG_DATA_DIRS`, `SSL_CERT_FILE`, `EDITOR=vim`, `PAGER=less`, `LANG` |
| `nix/nix.conf` | `build-users-group = _nixbld` (sixos's group, not Nix's default) and the certificates, for Nix run as root |
| `gitconfig` | `safe.directory = /etc/sixos`, so git reads it as any user |
| `nsswitch.conf` | where users, groups and host names come from. glibc copes without it, but leaves `errno` set, which `s6-setuidgid` takes for an error ("unable to get supplementary groups") |
| `ssl/certs/...`, `ssl/cert.pem` | Mozilla's certificate list. Without it git, curl and nix can't use https |

**Users.** Root and you, both with `hashed-password = "x"` (the real hashes
are in `/etc/shadow`, written by the installer). You get
`/home/<username>`, bash, and the groups `wheel _video _input _audio`.
`doas-conf` is `permit nopass root` and `permit :wheel` — members of wheel
type their password (sixos's own default is `nopass` for wheel).

**Targets.**

| target | what it does |
| --- | --- |
| `chrony` | keeps the clock right from `pool.ntp.org`, steps it when off by more than a second (after a suspend), syncs the hardware clock. A wrong clock makes every https certificate look expired, so browsers, git, curl and nix all fail. Its pid file and socket go to `/run/chrony`, not nixpkgs' `/var/run/chrony`, which doesn't exist here |
| `zram` | compressed swap in RAM, 50% of it |
| `pam-helpers` | installs the setuid `unix_chkpwd` at `/run/wrappers/bin`, where nixpkgs' PAM looks for it. Without it `doas` rejects every password |
| `etc-ssl` | links `/etc/ssl`, `/etc/nix`, `/etc/gitconfig` and `/etc/nsswitch.conf` into the current system, for systems installed before those existed |
| `nix-daemon` | the builder for `nix-build` run as a user. It runs the **`nix-package`** of [`mixins/base`](../mixins/base/default.nix) — the desktop nixpkgs' Nix, the same one the `nix` in `$PATH` is — and not sixos's default 2.3, which is too old to build today's nixpkgs (`/setup: No such file or directory`, see [configuring](configuring.md#when-a-build-dies-on-setup-no-such-file-or-directory)) |
| `sixos-config-owner` | `chown -R` of `/etc/sixos`, `.git` included, to you, so you can edit and commit the configuration without `doas` (it does nothing once the clone is already yours). Changing the *system* still takes `doas` — `sixos-rebuild` asks for it; this only decides who owns the files it builds from, and you are in `wheel` anyway. Runs after the mounts |

It also **removes** the `sshd` target sixos starts by default; the
[`sshd`](#sshd) mixin is what turns it back on.

**The locale** ([`base/locale.nix`](../mixins/base/locale.nix)) builds a
locale archive with that one locale in it and sets `LANG` and
`LOCALE_ARCHIVE_2_27`, which is where nixpkgs' glibc looks (any glibc since
2.27, so both package sets' programs find it). Without `LANG` everything
runs in the `C` locale.

## `boot-uefi`

[`mixins/boot-uefi.nix`](../mixins/boot-uefi.nix)

Booting the disk layout sixos-laptop's installer makes: GRUB (UEFI) on the
FAT partition labelled `ESP`, the root filesystem on the ext4 partition
labelled `sixos`.

The kernel and firmware come prebuilt from `desktop-pkgs`, so there is
nothing to compile. The firmware is the zstd-compressed copy NixOS itself
uses (0.9 GB instead of 2 GB; the kernel decompresses it), which is in the
binary cache because the NixOS ISOs contain it.

| setting | default | what it is |
| --- | --- | --- |
| `root-disk-modules` | `[ "nvme" ]` | what the initrd loads so the root disk appears. The installer detects it; SATA wants `[ "ahci" "sd_mod" ]` |
| `console` | `tty2` with `desktop`, else `tty1` | where kernel messages and the rescue `login:` prompt go |

The console asks for a user name and password (`console-autologin = false`),
it does not hand out a root shell. With the desktop it moves to tty2,
leaving tty1 to ly — so tty2 is where you go when the desktop is broken.

It also turns off sixos's initrd LVM (the root here is a plain partition,
and the base nixpkgs' static `lvm2` has no `dmsetup.static`), marks the
system as GRUB-booted so `deploy` and `nextboot` copy the kernel to
`LABEL=ESP`, and starts one target, `esp-modules`, which loads `vfat` and
its two codepage modules at boot: `nextboot` mounts the ESP with busybox
`mount`, which only tries filesystems the kernel already has, so without
this the mount fails with "Invalid argument".

More kernel parameters go in an inline mixin:

```nix
  { boot.kernel.params.__append = [ "mem_sleep_default=deep" ]; }
```

### Boot time

Three things upstream sixos does would otherwise make every boot slow.  This
mixin overrides the first two (which is what
[`patches/sixos/0007-initrd-contents-overridable.patch`](../patches/sixos/0007-initrd-contents-overridable.patch)
is for: upstream sets them with `__init`, which refuses to be overridden at
all).

**The initrd carries only the modules it loads.** Upstream puts the
machine's whole module tree in the initrd — on slave1 that was 142 MB of
`amdgpu`, `nouveau`, `xe`, `xfs` and every USB sound card ever made, in an
initrd whose entire job is to `modprobe nvme` and mount one partition. GRUB
reads all of it off the FAT partition through UEFI block I/O before the
kernel starts, and the kernel then unpacks it into RAM. Shipping
`makeModulesClosure` of `root-disk-modules ++ [ "ext4" ]` instead — nine
modules, 0.6 MB — takes the initrd from **145 MB to 2.1 MB**. (`deploy`
copies the kernel and initrd to the ESP twice over, as `normal` and
`fallback`, so a rebuild also writes ~30 MB to the ESP instead of ~320 MB.)

**The initrd retries the mount instead of sleeping.** Upstream's `early/run`
ends with `sleep 5  # yuck` — five seconds of every boot, whether or not the
disk is ready, and nvme's probe here finishes in well under a tenth of that.
`mount-root` now retries the mount every 100 ms instead, so the boot goes on
the moment the disk is actually there. Retrying the mount itself is the
whole of the wait: what is being waited for *is* "the root filesystem can be
mounted", so there is no separate readiness check that could be wrong about
it. It is also *safer* than the sleep — a disk that genuinely needs longer
than five seconds gets up to thirty, instead of having the mount fail under
it, and then makes one last attempt whose error is left on the screen before
the initrd drops to a shell.

**Coldplug does not log, and uses kmod.** Every service waits for mdevd to
go through the devices the kernel found, and mdevd handles them one at a
time, so whatever it runs per device is multiplied by all of them: on slave1
the first services only started ten seconds after mdevd did. Upstream's
`mdev.conf` logs each event to `/run/mdevd-events.log` through a pipeline of
about six processes, and looks modules up with busybox `modprobe`, which
parses the whole text `modules.alias` every time (1.7 s for slave1's
devices, against 0.24 s for kmod, which uses the indexed `modules.alias.bin`).
[`patches/sixos/0008-mdevd-faster-coldplug.patch`](../patches/sixos/0008-mdevd-faster-coldplug.patch)
turns the log off and gives mdevd kmod. To get the log back for debugging,
set `event-log-file` in that patch.

**The login screen doesn't wait for coldplug** (on a host with the
[`desktop`](#desktop) mixin, which does this part). It needs a keyboard, the
console and a writable disk, so the `login-input` target loads the keyboard
and clock drivers first thing, `login-gpu` loads the graphics driver next to
it, and ly waits for those. The rest — the touchpad, the seat, sound, the
fingerprint reader — comes up behind it. `session-ready` writes
`/run/session-ready` once it has, and `mango-session` waits for that file
(twenty seconds at most), so logging in quickly doesn't start a session with
half its devices. In the first moments the login screen therefore answers a
password but not yet a finger.

**GRUB's menu timeout is not set from here.** `grub.cfg` is written once by
the installer and sixos never regenerates it (updates only replace the files
under `/sixos/normal` and `/sixos/fallback`), so its `set timeout=3` — three
more seconds of every boot — has to be changed on the ESP by hand, once per
machine. [`scripts/make-grub-cfg`](../scripts/make-grub-cfg) prints the file
to copy there, taking the kernel command line from the built system so it
cannot drift from the machine it boots:

```sh
doas mkdir -p /run/esp
doas mount LABEL=ESP /run/esp
doas cp /run/esp/grub/grub.cfg /run/esp/grub/grub.cfg.bak   # keep a copy
scripts/make-grub-cfg | doas tee /run/esp/grub/grub.cfg
doas umount /run/esp
```

It writes a hidden menu with a one-second timeout, so a normal boot goes
straight through and holding <kbd>Esc</kbd> during that second brings the menu
back — which is how you reach the fallback entry.

**Do not set `timeout=0`.** It is tempting, and it does not do what the
guides claim. GRUB's `run_menu()` begins

```c
if (timeout == 0)
  {
    *auto_boot = 1;
    *notify_boot = timeout_style != TIMEOUT_STYLE_HIDDEN;
    return default_entry;
  }
```

— it returns the default entry before the keyboard is ever polled, so at `0`
there is no way into the menu whatever `timeout_style` says, and the fallback
entry becomes unreachable without an external disk. One second is the
shortest value that still leaves a door open.

This is the one piece of boot time that cannot be fixed from this repository;
everything else above is rebuilt by `sixos-rebuild switch`.

## `network`

[`mixins/network.nix`](../mixins/network.nix)

NetworkManager for Wi-Fi and wired networks, DHCP and `/etc/resolv.conf`:
`nmtui` (a text UI), `nmcli`, `wpa_cli`, `iw`.

It runs three targets — `dbus` (the D-Bus **system** bus),
`wpa-supplicant` (after `dbus`) and `networkmanager` (after both) — from
[`modules/db/dbus-system`](../modules/db/dbus-system),
[`modules/wp/wpa-supplicant`](../modules/wp/wpa-supplicant) and
[`modules/ne/networkmanager`](../modules/ne/networkmanager).

This is the mixin that creates the **system bus**, which is why
[`fingerprint`](#fingerprint) needs it (and says so, with an assertion).
Anything else that needs the bus adds itself the same way:

```nix
  targets.dbus.__input.packages.__append = [ desktop-pkgs.something ];
```

It also **removes** sixos's local DNS cache (`dnscache`): NetworkManager
writes each network's DNS servers to `/etc/resolv.conf` instead.

| setting | default | what it is |
| --- | --- | --- |
| `networkmanager-settings` | `{ }` | extra `NetworkManager.conf` settings, e.g. `{ main.dns = "none"; }` |

## `rescue-tools`

[`mixins/rescue-tools.nix`](../mixins/rescue-tools.nix)

Enough to repair or reinstall the machine from its own console, with no
second computer. No settings, no services, just programs: `git curl openssh
rsync`, `nano htop tmux file tree jq ripgrep ncdu lsof`, `w3m` (a text web
browser, for captive portals and docs), the disk and boot tools
(`util-linux e2fsprogs dosfstools gptfdisk parted efibootmgr`), `pciutils`
and `usbutils` (`lspci`, `lsusb`), and `unzip zip xz zstd`.

`vim`, `less` and `wget` come with [`base`](#base); `nmtui` with
[`network`](#network).

## `sound`

[`mixins/sound.nix`](../mixins/sound.nix) · the programs come with
[`desktop`](#desktop)

| setting | default | what it is |
| --- | --- | --- |
| `ignored-sound-cards` | `[ "pcsp" ]` | cards to keep out of the sound graph, named as `/proc/asound/cards` lists them |

PipeWire finds sound cards through libudev and skips every card that doesn't
carry a `SOUND_INITIALIZED` property. Elsewhere udev's own rule
(`78-sound-card.rules`) sets it once the card's subdevices exist; sixos runs
mdevd and no udevd, so nothing ever did: every card was skipped and `wpctl
status` listed no Audio Devices at all, only a "Dummy Output" sink that
plays into nothing. That, not a missing driver or a permission, is what made
this machine silent — `/dev/snd` was there all along, and already readable
by `_audio` ([`base`](#base)).

libudev-zero, which the rest of the desktop uses to enumerate devices
([services.md](services.md#what-systemd-would-have-provided)), cannot stand
in here: it lists only devices that have a device node, and an ALSA *card*
has none (its subdevices do). So this is the one place that keeps the real
libudev and writes the property into the udev database instead, which
libudev reads alongside sysfs. PipeWire then behaves as it does on NixOS:
real sinks and sources, the card's profiles (speakers, headphones, HDMI),
its routes, and its hardware mixer — so the volume keys move the card's own
volume, not a software one.

**Targets.**

| target | what it does |
| --- | --- |
| `sound-cards` | a oneshot, after `coldplug`: waits for `/sys/class/sound/card*` to appear (a card can show up a moment after coldplug finishes, as the backlight does), then writes `SOUND_INITIALIZED=1` into `/run/udev/data/+sound:<card>` for each one — or `ACP_IGNORE=1`, PipeWire's own "leave this card alone", for the cards in `ignored-sound-cards` |

A card plugged in *during* a session still isn't picked up: PipeWire would
want a udev hotplug event for it, and mdevd's rebroadcast is the kernel's
own format (for libudev-zero), not that. Log out and back in and the new
card is there.

**Realtime audio.** This mixin also writes
`/run/current-system/etc/security/limits.conf`, which raises `rtprio` to 99
and `memlock` to unlimited for the `_audio` group. A low-latency audio
thread (PipeWire's, JACK's, [Septabee](#art)'s) needs `SCHED_FIFO`, which
the kernel grants to `CAP_SYS_NICE` *or* to a process whose `RLIMIT_RTPRIO`
is non-zero, and it needs to `mlock()` its buffers past the 8 MiB default.
Rlimits are what works here, rather than `setcap` on the program: they are
inherited across `exec` and namespaces like any other process attribute, so
they reach a program inside a `buildFHSEnv` sandbox, where file
capabilities are dead (bubblewrap's user namespace costs it
`PR_SET_NO_NEW_PRIVS`).

`rtprio` is **99**, the kernel's maximum, where limits.conf examples
usually show 95 — because a program need not settle for the ceiling it is
handed. Septabee's check runs `septabee-sounds --realtime-poke`, which does
`prlimit64(0, RLIMIT_RTPRIO, {99, 99})` and calls realtime unavailable if
that fails. At a ceiling of 95 it fails with `EPERM`, since raising a
*hard* limit needs `CAP_SYS_RESOURCE` — the other half of the `setcap
cap_sys_nice,cap_sys_resource` Septabee suggests, which cannot work here.
At 99 the same call asks for the hard limit it already has, and keeping a
hard limit where it is needs no privilege. This is separate from whether a
realtime thread can be created at all: `sched_setscheduler(SCHED_FIFO, 83)`
succeeded even at 95. Only the poke failed, and the poke is what the setup
screen reports.

`pam_limits` is what applies the file, at login, from every PAM stack here
([`pam-unix.nix`](../mixins/base/pam-unix.nix),
[`fingerprint`](#fingerprint)) — and it is passed the path explicitly with
`conf=`, because today's nixpkgs builds PAM looking for its own
`limits.conf` *inside the store*, where it finds nixpkgs' stock file with
nothing in it. That reads as success and logs nothing, so the symptom is
everything looking right and no limit being raised. It is a per-session
thing either way: changing the file needs a fresh login, not a `switch`.
Check with

```
grep -E 'realtime priority|locked memory' /proc/$$/limits
```

[`base`](#base) writes an empty `limits.conf` on hosts without this mixin,
because `pam_limits` treats a `conf=` file that isn't there as a hard error
and the stacks use `required`.

## `desktop`

[`mixins/desktop/default.nix`](../mixins/desktop/default.nix) ·
[`session.nix`](../mixins/desktop/session.nix) ·
[`packages.nix`](../mixins/desktop/packages.nix) ·
[`menu/`](../mixins/desktop/menu/default.nix)

The [ly](https://codeberg.org/fairyglade/ly) login screen on tty1, which
starts the [mango](https://github.com/DreamMaoMao/mangowc) Wayland
compositor with everything mango's default config expects. Without this
mixin a machine boots to a text login.

| setting | default | what it is |
| --- | --- | --- |
| `session-commands` | `[ ]` | programs started when you log in and killed when mango exits: `[ "waybar" ]` ([services.md](services.md#programs-that-run-with-your-session)) |
| `ly-settings` | `{ }` | extra `/etc/ly/config.ini` ([`res/config.ini`](https://codeberg.org/fairyglade/ly) lists them all) |
| `menu-laptop` | `true` | include the menu utilities only a laptop wants: the power profiles, and the `power-profile` target that makes them writable without root. `false` on a machine with no battery: no `Super+B`, no power profile entry in `sixos-menu`, nothing of it in `sw` |
| `menu-idle` | `{ lock = 10; screen-off = 12; }` | minutes of nothing happening before the screen locks and before the screens turn off. `0` turns one of them off; both `0` and mango doesn't start `sixos-idle` at all. A misspelled attribute is an error |
| `menu-keepassxc-database` | `null` — the first `.kdbx` under your home directory | which database `sixos-pass` opens |

**The session.** There is no systemd and no logind, so nothing would give
you a session bus or user services. `mango-session` does it instead: it
exports the session environment, runs `dbus-run-session`, starts sound, an
ssh-agent and your `session-commands` in the background, then becomes
mango — and kills them all when mango exits. ly runs it because the mixin rewrites the
`Exec=` of mango's `.desktop` file from `mango` to `mango-session`.

Two things the environment settles: `XDG_CONFIG_DIRS` points at
`sw/etc/xdg`, which is where the files saying *which portal does what* live,
and `NIXOS_OZONE_WL=1`, which makes nixpkgs' Electron programs (Discord)
run on Wayland rather than X11.

**One ssh-agent for the whole session**, on `/run/user/<uid>/ssh-agent`,
which is what `SSH_AUTH_SOCK` points at everywhere in the session. The path
never changes, so every terminal, editor and git finds the same agent: no
`eval "$(ssh-agent -s)"` per shell, each one leaving another agent behind.
It starts when you log in and is killed when mango exits, so a key you
`ssh-add` is held for exactly as long as the session.

mango itself is wrapped with `LD_LIBRARY_PATH` pointing at `libudev-zero`.
sixos has no udevd (it uses mdevd), and nixpkgs' libinput and wlroots are
linked against systemd's libudev, which only reports devices udevd has
processed — so mango would find no keyboard and no mouse. `libudev-zero` is
a drop-in replacement for exactly that; overriding the RUNPATH at run time
means nothing has to be rebuilt.

**Sound** is PipeWire: `pipewire`, then (once its socket exists)
`wireplumber` and `pipewire-pulse`. `wpctl status` lists the devices. It is
always started, it is not a `session-command`. What makes the sound *cards*
visible to it is the [`sound`](#sound) mixin — this mixin brings the
programs, that one the cards, and a machine with a sound card wants both.
The audio script also clears `LD_LIBRARY_PATH` first: mango's wrapper puts
libudev-zero ahead of the real libudev for everything it starts, and
libudev-zero cannot see a card, so leaving it in would leave the session
silent.

**What's in the session:** `foot` (terminal, Alt+Return),
`instantmenu` with the utilities made of it ([the menu](#the-menu), below),
mesa, the portals (`xdg-desktop-portal` with the
`-wlr`, `-termfilechooser` and `-luminous` backends — [the portals](#the-portals)),
`nnn` (the file manager, and the file picker), `xdg-user-dirs` (the home
folders, made at login), `mako` and `libnotify` (notifications — the
first `notify-send` starts mako, it needs no entry anywhere), `cliphist`
and `wl-clip-persist`, `libsecret` (`secret-tool`, and the library programs
store passwords through), `grim slurp wayfreeze satty` (screenshots),
`wl-clipboard`, `brightnessctl`, `xdg-utils`, `wev` (shows key events, for
writing bindings), and the Adwaita and hicolor icon themes. The portals and
mako are started on demand over D-Bus, not at boot; so is the keyring, which
is KeePassXC ([below](#the-keyring)) and is also started with the session.

**Keys and `/etc/mango`.** `/etc/mango/config.conf` is mango's own default
config with one line added at the end, `source=/etc/mango/sixos.conf`, and
that file adds what mango's defaults don't have:

| key | does |
| --- | --- |
| `Print` | freeze the screen, select an area, annotate it in satty; saved to `~/Pictures/Screenshots`, Ctrl+C copies |
| `Shift+Print` | the whole screen, straight to the clipboard |
| volume, mute, mic mute, brightness | `wpctl` and `brightnessctl` |

Plus three `exec-once` lines: `dbus-update-activation-environment` (so the
portals, which start later, can find the compositor), `wl-clip-persist` (the
clipboard survives closing the program you copied from) and the two
`wl-paste --watch cliphist store` watchers, and three `gesturebind` lines:
four fingers on the touchpad moving left or right switch workspaces, up
opens the overview. On a host with the [`touchscreen`](#touchscreen) mixin
there is one more line at the end, `source=/etc/mango/touchscreen.conf`,
which is all that mixin needs from this one. If you copy the config to
`~/.config/mango/`, keep the `source=` line and all of this keeps working
and keeps updating.

`sixos.conf` also `source=`s `/etc/mango/menu.conf`, which is where the
menu's keys live ([the menu](#the-menu)). A `bind` of your own *after* that
`source=` line wins over it, which is how
[`dotfiles/mango/config.conf`](../dotfiles/mango/config.conf) keeps
`Super+V` for something else. mango's own default config names rofi in two
places (the `Alt+Space` bind and two `layerrule`s); both are rewritten as
`/etc/mango/config.conf` is built, since a later `source=` could only *add*
a second `Alt+Space` and mango would then run both.

**Fonts:** DejaVu, Noto with colour emoji, Iosevka, and the Nerd Fonts
symbols-only font for icons next to any font. A `fontconfig` alias makes
Iosevka the `monospace` font, which is what foot and every editor asks for.

**The browser.** Helium if the host has the [`helium`](#helium) mixin,
else Firefox if it has [`firefox`](#firefox), else qutebrowser if it has
[`qutebrowser`](#qutebrowser): that sets `$BROWSER` and writes a
`mimeapps.list` for http, https, html and pdf (with qutebrowser, video and
audio go to mpv).

**Targets.**

| target | what it does |
| --- | --- |
| `seatd` | seat management, so mango can use the GPU and input devices without being root. Members of `_video` may take the seat |
| `run-user` | creates `/run/user/<uid>`, mode 0700, owned by you. ly sets `XDG_RUNTIME_DIR` to it but doesn't create it (elsewhere logind does) |
| `ly` | the login screen on tty1. mango is the only session offered (ly's built-in "shell" and "xinitrc" entries are turned off; tty2 has a console login if you want a plain shell), and you are the default user. Starts after `seatd`, `run-user`, `pam-helpers`, and `sound-cards` too when the host has the [`sound`](#sound) mixin, so a session never starts PipeWire before the cards are visible to it |
| `backlight` | gives `_video` write access to `/sys/class/backlight/*/brightness`, so the brightness keys and `brightnessctl` work. Elsewhere this is a udev rule. It waits up to ten seconds, because the GPU driver may create the backlight a little after boot |
| `xdg-etc` | makes `/etc/xdg` a link to the session's own `sw/etc/xdg`, so a program started from somewhere that never set `XDG_CONFIG_DIRS` — a tty, an ssh login, a `.desktop` file run from outside mango — reads the same `gtk-3.0/settings.ini` as everything else instead of coming up unthemed. A real directory at `/etc/xdg` is left alone, like `etc-ssl`'s |
| `power-profile` | the same for the three files that say how hard the CPU may work — `/sys/firmware/acpi/platform_profile` and each policy's `scaling_governor` and `energy_performance_preference` — so `sixos-power-profile` needs no root. Only with `menu-laptop` |

## The portals

[`mixins/desktop/session.nix`](../mixins/desktop/session.nix) (`portals`) ·
`/run/current-system/sw/etc/xdg/xdg-desktop-portal/mango-portals.conf` ·
`/etc/xdg/xdg-desktop-portal-{wlr,termfilechooser}/config`

`xdg-desktop-portal` is a front end: a program asks *it* to take a screenshot,
share a screen or open a file, and it hands the request to whichever **backend**
implements that interface. Two are installed:

| interface | backend | what it is |
| --- | --- | --- |
| `Screenshot`, `ScreenCast` | `wlr` | screen sharing and screenshots; colour picking is `slurp -p` + grim, built in |
| `FileChooser` | `termfilechooser` | the open/save dialog, answered by nnn in a foot window |
| `Settings` | `luminous` | the light/dark preference every toolkit asks for |
| `Access` | `luminous` | the "allow this?" dialog other portals put up |
| `RemoteDesktop` | `luminous` | injected input — what Wayland auto-type needs |
| everything else | *none* | `default=none`, below |

`luminous` is [xdg-desktop-portal-luminous](https://github.com/waycrate/xdg-desktop-portal-luminous),
a second wlroots backend (not a GNOME or Hyprland one). It also implements
Screenshot and ScreenCast, but those stay with `wlr`.

`default=none` rather than a catch-all means every interface either has a
backend named outright or has none at all, so nothing is quietly answered by a
backend that happens to list this desktop in its `.portal` file's `UseIn=`.
(Those `UseIn=` lines do not mention `mango` at all — upstream ships
`dwl;sway;river;...` — which is exactly why naming the backend per interface
matters here. `portals.conf` wins over `UseIn=`.)

**No gtk backend.** What it used to provide is covered: `Settings` and
`Access` by luminous, `FileChooser` by termfilechooser. What is left over —
`AppChooser` (the "Open with ..." dialog for a type no program is registered
for), `Print`, `Email`, `Account`, `Wallpaper`, `Lockdown` — only ever mattered
to sandboxed programs, and there are none here. `Notification` needs no backend
either: a program here talks to mako over `org.freedesktop.Notifications`
directly, and `Inhibit` likewise goes straight to mango's
`zwp_idle_inhibit_manager_v1`.

**Every toolkit's file dialog is the portal's**, which is to say nnn, because
the session sets `GTK_USE_PORTAL=1` and
`QT_QPA_PLATFORMTHEME=xdgdesktopportal`. Without those each toolkit draws its
own dialog and only sandboxed programs would ever see nnn. `GTK_USE_PORTAL`
also covers Chromium and Electron — Discord, Helium — because they ask GTK for
the dialog rather than talking to the portal themselves.

**The theme.** GTK never asks the portal what a theme *is*, only whether to be
dark, so `sw/etc/xdg/gtk-3.0/settings.ini` and `gtk-4.0/settings.ini` set the
theme, icons, cursor and UI font, and luminous's `Settings` carries light/dark
on top of that. Both halves are needed. The two files differ because GTK3 and
GTK4 take different keys and GTK prints `Unknown key gtk-...` for anything it
does not recognise: `gtk-button-images`, `gtk-menu-images` and
`gtk-application-prefer-dark-theme` are GTK3's alone.

**Choosing what to share** is `sixos-portal-choose`: **you click the window or
the screen you want**, and instantmenu is what offers that choice and catches
everything clicking cannot reach.

xdg-desktop-portal-wlr has no picker of its own — left at
`chooser_type=default` it hunts for slurp, wmenu, wofi, rofi, bemenu, mew or
fuzzel on `$PATH` and, finding none, shares an arbitrary output without asking,
which is why screen sharing on a wlroots desktop is so often reported as
"shares the wrong screen" or "does nothing". So it is given ours, as a `dmenu`
chooser: xdpw writes one line per source on stdin — `Monitor: <name>
<description>` per screen, `Window: <title> (<identifier>)` per open window —
and reads back the one line chosen. Anything that is not one of those lines
counts as "no".

The menu's first two entries are `Click a window ...` and `Click a screen ...`,
then every source as a line you can pick with the keyboard.

- **A screen**: `slurp -or` names the output under the click, and that name is
  matched back to the line xdpw gave us.
- **A window**: there is no Wayland protocol for "which toplevel is under the
  pointer" — `ext-foreign-toplevel-list-v1` lists windows but not where they
  are. mango's own IPC has both, so `mmsg get all-clients` supplies one
  `x,y WxH <label>` box per on-screen window and `slurp -r -f '%l'` returns the
  label of the one clicked. The join between the two lists is exact and not a
  guess: mango's `foreign_toplevel_id` *is* the identifier xdpw puts in its
  label, so the identifier is matched on and never the title.
- **A window on another tag** has no box — `is_visible` is false, there is
  nothing on screen to click — so it stays a line in the menu. That is what
  the list is for.

Escape at either step shares nothing.

**Windows are offered even when the program asked only for a screen.** A
program states which source types it wants and xdpw lists only those, so a
request for "a screen" comes with no window in it however many are open —
and that is exactly what Electron sends, because with PipeWire it cannot
enumerate sources itself, so Discord's picker shows one "Entire Screen" entry
and asks for a monitor. xdpw is stricter about what it *lists* than about what
it accepts, though: the label handed back is matched against every output and
toplevel it knows of, `type_mask` having already done its work. So when no
window was offered, the open windows are added to the list, labelled exactly as
xdpw labels them, and picking one works. If a title changes in between, the
label stops matching and nothing is shared, which is no worse than cancelling.

Per-window sharing works at all because mango implements
`ext-foreign-toplevel-image-capture-source-manager-v1` and xdpw 0.8 knows how
to use it; older writeups saying wlroots can only share whole outputs are out
of date.

A browser (and Discord, and everything else on Chromium) opens what you picked
**twice**: once for the preview in its own dialog, then again, with a "restore
token", when you press *Share*. xdpw 0.9 can only restore a screen, and only
when `XDPW_PERSIST_MODE` is set, so a shared window used to end in a second
picker and no picture.
[`patches/xdg-desktop-portal-wlr/0001`](../patches/xdg-desktop-portal-wlr/0001-restore-a-shared-window.patch)
makes it restore windows too, and our service file sets the variable to
`transient`: a program may reopen what you shared with it until it exits.

**The file picker is nnn**, in a foot window, run by `sixos-filechooser`:

- **opening**: `Enter` takes a file; `Space` marks several and `q` takes them.
  For a folder, go into it and press `q`.
- **saving**: a line to edit, already holding the suggested path. `Enter` saves,
  `Tab` completes, `Ctrl+O` browses with nnn (pick a file to replace it, or
  `Ctrl+G` to take the folder you are in), `Ctrl+C` cancels. It asks before
  replacing a file or making a folder.

It replaces the package's own `nnn-wrapper.sh`, whose way of saving is to have
you pick a placeholder file; the comment on `sixos-filechooser` in
[`session.nix`](../mixins/desktop/session.nix) lists what else goes wrong with
it. GTK, Qt and Chromium programs all come here when they ask the portal; one
that draws its own file dialog (GIMP, Krita) keeps it.

**Each backend is told its config file on the command line**, in our own copy
of its D-Bus service file (`--config=...`). This is not a detail to skip: both
backends find a config by searching
`$XDG_CONFIG_HOME/<name>/{$XDG_CURRENT_DESKTOP,config}` and then
`SYSCONFDIR/xdg/<name>/…`, and their man pages call that second path
`/etc/xdg` — true of a `/usr` install, **false here**. meson compiles
`-DSYSCONFDIR="<prefix>/etc"` in, so each backend only ever looks inside its
own store path, where nothing but its shipped default can be. Left to itself
termfilechooser therefore runs `yazi-wrapper.sh` under `kitty` — neither
installed — and the file dialog dies with `could not execute … exit code -127`,
which the asking program sees as `AccessDenied` and shows as *nothing
happening at all*. `sw` resolves two packages offering the same file in favour
of the earlier one in its list *and warns about it on every build*, so
`portal-services` is `lib.hiPrio` instead: a collision goes quiet only when one
side outranks the other.

The copies in `sw/etc/xdg/xdg-desktop-portal-{wlr,termfilechooser}/config` are
there to read and to copy from, not to be found. `~/.config/<backend>/config`
*is* a directory they search, so a copy there wins over the one named on the
command line.

## The keyring

[`mixins/desktop/session.nix`](../mixins/desktop/session.nix) (`secrets`) ·
needs the [`apps`](#apps) mixin, which is where KeePassXC comes from

The keyring is what answers when a *program* wants to store a password --
Discord's login token, a Wi-Fi key, a browser's saved logins. It is a D-Bus
service under the name `org.freedesktop.secrets`, and here KeePassXC owns it,
so those passwords land in the same database as the ones you type yourself
and travel with it (through [`syncthing`](#syncthing)) to every machine.
There is no gnome-keyring: a second store for the same kind of secret, with a
second password to unlock it, is exactly what this avoids.

Three things have to be true, and the mixin does the first two:

1. `FdoSecrets/Enabled=true` in `keepassxc.ini`. It is **off** in KeePassXC's
   defaults, and without it KeePassXC never claims the name. KeePassXC writes
   that file itself whenever a setting changes, so it can't be a read-only
   link from the generation like the [`dotfiles`](#dotfiles) files are;
   instead `sixos-secrets` edits the one key it needs and copies every other
   line through untouched.

   This is the one setting it writes **at every login**, rather than only when
   it is missing, and the reason is KeePassXC itself: when claiming
   `org.freedesktop.secrets` fails it answers by turning the setting off and
   saving that. A second KeePassXC starting while one already holds the name
   is enough -- and a stale `/tmp/keepassxc-<user>.lock` is enough to cause
   *that*, since the single-instance lock is per user and lives outside your
   home. Nothing says so out loud, so from then on programs quietly have
   nowhere to put a password and the only hint is that saving stopped
   working. Putting it back each login means a machine cannot end up silently
   without a keyring; the GUI toggle still works for as long as the session
   lasts.
2. KeePassXC running. It registers the name itself rather than being started
   on demand, so `mango-session` starts it at login (through
   `sixos-await-mango`, since it draws a window -- see
   [services.md](services.md#programs-that-run-with-your-session)) and stops
   it when mango exits. A `org.freedesktop.secrets.service` file is installed
   as well, so a program that asks for a secret while KeePassXC is *not*
   running starts it instead of failing.
3. **A group in the database marked as exposed**, in Database Settings ->
   Secret Service Integration. That setting lives inside the `.kdbx`, so no
   amount of configuration here can do it -- it is done once, by hand, in the
   GUI. Until then the bus name is there and every request is answered with
   an empty list of collections, which a program reads as "nowhere to store
   this", the same as having no keyring at all. It is not an error and
   nothing logs one, which is why it is easy to miss.

The other four settings are written **only when they are absent**, and are
yours to change afterwards -- none of them can break the keyring:

| setting | why |
| --- | --- |
| `GUI/MinimizeOnClose` | closing the window would otherwise quit KeePassXC and take the keyring with it |
| `GUI/MinimizeOnStartup` | logging in should not open a password manager in your face |
| `SSHAgent/Enabled` | an entry carrying a private key is offered to the session's ssh-agent instead of the key sitting unencrypted in `~/.ssh`. Does nothing until an entry actually has one |
| `Browser/Enabled` | the `keepassxc-proxy` end of browser integration. Does nothing until the extension is installed on the other side |
| `FdoSecrets/ConfirmAccessItem` | **off.** KeePassXC's default is an "allow this program to read these entries?" dialog per request, and its *Remember* button remembers only for the life of that D-Bus connection — so a program that restarts asks again, for ever. Discord asking on every launch is that dialog. Off, a program that can reach the Secret Service may read the group you marked exposed, which is what marking it said |
| `Security/LockDatabaseIdle` | **off.** KeePassXC re-locks after 15 minutes idle, and each re-lock means the next program wanting a password puts a master-password prompt on screen. The screen lock replaces it — see below |

`FdoSecrets/ShowNotification` is deliberately left **on** (its default): with no
per-access dialog, mako saying "Discord read *entry*" is what is left to notice
by. `FdoSecrets/ConfirmDeleteItem` stays on too — deleting is not reading.

**The screen lock locks the database.** `sixos-lock` runs `keepassxc --lock`
before it starts swaylock, so the database is unlocked exactly while the session
is, and locked by the same key (`Super+Shift+X`), the same `menu-idle` timeout
and the same `sixos-session` suspend that locks everything else. That is the
boundary the 15-minute timer above used to be. KeePassXC's own
`Security/LockDatabaseScreenLock` is no use here: it waits for an
`org.freedesktop.ScreenSaver` signal on the session bus, and swaylock sends
none (there is no screensaver service and no logind), so it would never fire.

There is no tray icon -- mango provides no `StatusNotifierWatcher` -- and
KeePassXC handles that by minimising the window rather than hiding it (it
checks, so the window can never become unreachable); `Super+Shift+K` raises
it again.

`Security/LockDatabaseIdle` is left at KeePassXC's default: the database
locks after 15 minutes of nothing happening, and the next program to ask for
a secret makes KeePassXC ask you to unlock it. That is a deliberate default,
not a gap -- change it in Settings -> Security if you would rather it stayed
open.

## The menu

[`mixins/desktop/menu/default.nix`](../mixins/desktop/menu/default.nix) ·
[`desktop-entries.awk`](../mixins/desktop/menu/desktop-entries.awk) ·
[`emoji-items.awk`](../mixins/desktop/menu/emoji-items.awk) ·
[`kaomoji.txt`](../mixins/desktop/menu/kaomoji.txt) · part of `desktop`

[instantmenu](https://github.com/instantOS/instantMENU) (5.2.4, built in
[`packages.nix`](../mixins/desktop/packages.nix); nixpkgs has no package for
it) reads items on stdin and prints the chosen one on stdout, like dmenu,
and draws itself on mango through `wlr-layer-shell` — no XWayland, no
toolkit. It is the only menu here, and everything below is a small program
that pipes items into it. rofi is gone.

The items are [marked up](../mixins/desktop/menu/default.nix): one leading
`{...}` block per line carries `value=` (what the menu prints, instead of
the label), `match=` (extra words a search finds the item by), `icon=` (a
Nerd Fonts icon — `instantmenu icons search power` lists the names),
`heading`, and a colour. Anything malformed in that block — an unknown
attribute, an unresolved icon, an *empty* `match=` or `value=` — makes the
whole line literal rather than an error, so a utility either builds its
items with `awk`/`jq` that cannot produce one, or hands instantmenu a file
built at rebuild time. `instantmenu skill`, `--help` and `man instantmenu`
are the rest of it.

| utility | key | what it does |
| --- | --- | --- |
| `sixos-menu` | `Super+A` | every utility below, in one menu |
| `sixos-launcher` | `Alt+Space`, `Super+Shift+Return` | the `.desktop` programs, the ones you pick most often first (instantmenu's `--frecency-cache`, in `~/.cache/instantmenu`). Typing something that matches nothing is refused |
| `sixos-run` | | any program on `PATH`, by name (`instantmenu_path` lists them), for the ones with no `.desktop` file |
| `sixos-open [FILE]` | `Super+Shift+O` | open a file with a program you pick: the ones whose `MimeType=` claims the file's type first, then every other program. With no argument it asks for a path (`~/` is expanded) |
| `sixos-clipboard` | `Super+V` | an older clipboard entry, out of cliphist |
| `sixos-emoji` | `Super+E` | an emoji: copied, and typed into the window that had the keyboard (`wtype`). `Alt+C` only copies |
| `sixos-emoji kaomoji` | `Super+Shift+E` | the same for `¯\_(ツ)_/¯` and the hundred others in [`kaomoji.txt`](../mixins/desktop/menu/kaomoji.txt) |
| `sixos-pass` | `Super+K` | a KeePassXC entry's password on the clipboard for 45 seconds; `Alt+U` copies the user name. Only on a host with the [`apps`](#apps) mixin, which is where KeePassXC comes from |
| KeePassXC's window | `Super+Shift+K` | raises the KeePassXC that is already running as [the keyring](#the-keyring) (a second `keepassxc` raises the first rather than starting another). Also only with the [`apps`](#apps) mixin |
| `sixos-windows` | `Super+W` | jump to a window, the ones hidden in the scratchpad included; hide the focused one, or toggle the scratchpad |
| `sixos-layout` | `Super+S` | save which workspace every window is on under a name, and put it back later. `Alt+D` in the menu deletes one |
| `sixos-brightness` | `Super+F2` | the backlight, as a bar you drag (`instantmenu slide`); it follows the bar live, and opens on the current value. In every slider the arrow keys move it, and `Shift` with them moves it faster |
| `sixos-volume` | `Super+F3` | the default sink's volume the same way, up to the same 150% the `XF86` keys allow |
| `sixos-tint` | `Super+F4` | how red the screen is, in kelvin — 6500 is neutral, lower is warmer. Held by a `wl-gammarelay-rs` this starts on demand and leaves running, because wlroots puts the original gamma back the moment the program that set it exits |
| `sixos-session` | `Super+X` | lock, log out, suspend, reboot, power off — the last three ask again first |
| `sixos-lock` | `Super+Shift+X` | the screen locker (swaylock), in dotfiles/mango's colours. With the [`fingerprint`](#fingerprint) mixin, `Enter` on an empty field asks for your finger |
| `sixos-power-profile` | `Super+B` | performance / balanced / power saver, with the battery in the heading. Only with `menu-laptop` |
| `sixos-idle` | | started by mango: locks the screen and turns the screens off after `menu-idle` minutes |
| `sixos-desktop` | | not a menu: it reads the `.desktop` files for the three utilities that need them |

Each one is its own program on `PATH`, so they all work from a terminal
too, and `sixos-menu` only runs the others. The keys are
`/etc/mango/menu.conf`, which `/etc/mango/sixos.conf` `source=`s.

**`.desktop` files** are read in one place, by `sixos-desktop`:
`sixos-desktop list` writes one tab-separated line per program found in
`XDG_DATA_DIRS` (path, name, `Exec`, `Terminal`, whether it asks to be
listed, `MimeType`, `StartupWMClass`, and the words a search should match),
and `sixos-desktop exec FILE [ARG]` starts one. Only the `[Desktop Entry]`
section is read, and only its unlocalised keys; the first file with a given
name wins, which is XDG's own rule for the same program installed twice.
`Exec=`'s field codes (`%f`, `%u`, `%i` ...) are dropped and the file is
passed as one more argument instead of being substituted in, so a path with
a space in it stays one argument; `Terminal=true` puts `$TERMINAL` in front;
and everything is started with `setsid`, so it outlives the menu that
started it. (nixpkgs' `dex` can start a `.desktop` file but cannot list
them, cannot open a file with one, and would need `--term` here anyway.)

**Emoji and kaomoji** are items built once per rebuild, not each time the
menu opens. The emoji come from Unicode's `emoji-test.txt`, pinned by hash
like any other source; `emoji-items.awk` keeps the fully-qualified
characters, puts the group in `match=` so a search for "food" or "flag"
works, and leaves out the skin-tone variants (2000 of the 5000 lines; one
line of the awk program brings them back). The kaomoji are
`name<TAB>kaomoji` in a file you can add to. Both go through `value=`, which
is the one place instantmenu's markup needs escaping — a backslash escapes
the next character inside a quoted value, and `¯\_(ツ)_/¯` is full of
backslashes — so the generators double every backslash and quote.

**`sixos-pass`** never opens KeePassXC: `keepassxc-cli` reads the database
password on stdin when stdin isn't a terminal, which is what lets
instantmenu's `--password` prompt ask for it. The password goes to the
clipboard, and then: `cliphist delete-query` takes it straight back out of
the clipboard history (the session stores *every* copy, which would keep it
for good), and after 45 seconds the clipboard is cleared — unless something
else has been copied since, which is already a clipboard without the
password in it.

**`sixos-windows`** and **`sixos-layout`** talk to mango over its IPC
socket (`mmsg get all-clients`, `mmsg dispatch ...`, `jq`). A window is
brought back with `focusid client,<id>`, which also takes it out of the
scratchpad — mango's own `restore_minimized` always restores the last
window hidden, whichever one you ask for.

A layout is a file of tab-separated lines in
`~/.local/share/sixos/layouts/<name>`, so it can be read and edited by hand
and kept with your dotfiles:

```
active  2
layout  1  tile
client  1  foot   tile   0  0  1280  720  /run/current-system/sw/share/applications/foot.desktop
client  2  krita  float  40 60 1200  800  -
```

Saving writes which workspace was in view, each workspace's mango layout
(by name — mango reports a symbol, which goes back through `mmsg get
layouts`), and every window's workspace, floating state, geometry and the
`.desktop` file that would start it again (found by `StartupWMClass` or by
the file's name matching the window's `appid`; `-` when there is none).
Restoring sets each workspace's layout, then places every window: a running
one is moved with `tagsilent`, and one that isn't running is started and
waited for, up to fifteen seconds. Two windows of the same program don't
both end up on the first one's workspace — each window is used once. A
floating window only needs `movewin` and `resizewin`, since `movewin` makes
a tiled window float by itself.

The client lines are saved sorted by workspace, because of mango's
`tag_gather` (`1` in [`dotfiles/mango/config.conf`](../dotfiles/mango/config.conf)):
with it, occupied workspaces are compacted to 1..k every time a window
moves, so a window sent to workspace 5 while only 1 and 2 are in use lands
on 3. Both saving and restoring see the same compacted numbers, and filling
the workspaces in ascending order is what makes the result match the file.
Restoring is best-effort either way: a program that doesn't start leaves a
gap, and with `tag_gather` the windows after it move up into it.

**Power off, reboot and suspend** need root: s6's shutdown fifo and
`/sys/power/state` are root's alone. `sixos-power-do` asks `doas` for
itself when it isn't root, and the mixin adds one `doas` rule per action —
`permit nopass`, since ly's F1 and F2 already power the machine off and
reboot it without a password. The rules name
`/run/current-system/sw/bin/sixos-power-do` because doas compares the
command it is given with the rule letter for letter (it doesn't resolve the
path), and they spell out the argument too, since `cmd` on its own would
allow any. Suspend is `mem` into `/sys/power/state`, the kernel's own way
in with no logind to ask.

**Locking and idling.** swaylock checks your password through
`/etc/pam.d/swaylock`, which this mixin writes from the same `pam-unix`
file as ly and doas (and it needs the base mixin's `pam-helpers` target,
whose `unix_chkpwd` is what actually reads `/etc/shadow`). `sixos-idle` is
swayidle with two timeouts: `sixos-lock`, and `wlopm --off '*'` with an
`--on` on resume. mango implements both protocols that needs —
`ext-idle-notify`, which is how swayidle knows you stopped, and
`wlr-output-power-management`, which is how wlopm turns a screen off.
There is no `before-sleep`: that works through logind's `PrepareForSleep`
signal, so `sixos-session` locks the screen itself before it suspends.

**The power profiles** are three sysfs writes, not
power-profiles-daemon (which wants logind and polkit):
`/sys/firmware/acpi/platform_profile` where the firmware has one (newer
ThinkPads; the X280 has none), and each CPU policy's `scaling_governor` and
`energy_performance_preference` — with `intel_pstate`, the latter is what
actually decides how freely the machine turbos. The `power-profile` target
is what makes those files writable by `_video`; without it running, the
menu says so instead of failing quietly.

**The look** is `~/.config/instantmenu/config.toml`, which is
[`dotfiles/instantmenu`](../dotfiles/instantmenu/config.toml) on a host with
the [`dotfiles`](#dotfiles) mixin: Iosevka and this repo's mango colours.
The utilities pass only the shape they need (how many lines, a prompt), so
that one file is the look of all of them. instantmenu reads nothing else
from it and refuses to start on an unknown key or an unparseable colour.

## `touchscreen`

[`mixins/touchscreen/default.nix`](../mixins/touchscreen/default.nix) ·
[`packages.nix`](../mixins/touchscreen/packages.nix) ·
[`sixos-corner.c`](../mixins/touchscreen/sixos-corner.c) · needs `desktop`

What makes a touch panel usable on its own. mango takes touches with or
without this mixin (and a drawing tablet's pen, which is what the
[`art`](#art) mixin cares about); what is missing without it is anything
that *interprets* a touch — there is no on-screen keyboard, no swipe does
anything, and a tap on a program that has no touch support of its own does
nothing, because `touch_enable_mouse_emulation` is off. Leave it out of a
machine with no touch panel and the desktop is keyboard, touchpad and mouse,
with nothing of this in its `sw`.

| setting | default | what it is |
| --- | --- | --- |
| `touchscreen-keyboard` | `{ }` — wvkbd's own size: a keyboard the full width of the screen | the on-screen keyboard, for the screen it is drawn on: `{ side-margin = 165; height = 240; font = "Iosevka 18"; }`. Any attribute left out keeps wvkbd's default; a misspelled one is an error |
| `touchscreen-corner-size` | `44` | how many pixels square the top-left corner key is (about a fingertip) |

**What a finger can do.**

| gesture | does |
| --- | --- |
| swipe in from the right | next workspace |
| swipe in from the left | previous workspace |
| swipe in from the bottom | mango's overview |
| tap the top-left corner | open Hexecute |
| hold the top-left corner | Super: a second finger anywhere drags a window |
| hold the corner + tap two fingers | copy |
| hold the corner + tap three fingers | paste |
| a shape you taught Hexecute | whatever you taught it to run |

**`sixos-touch`** is the one program mango starts (`exec-once`, so it has
mango's environment), and it starts the rest: `wvkbd` hidden, `sixos-corner`
once, and one `lisgd` per touchscreen with the three edge swipes. It finds
the touchscreens itself in `/sys/class/input`: a device that is *direct* (a
screen, not a pad), reports multitouch positions, and is not a pen. It also
finds the touchpad the same way (a *pointer* with multitouch), and passes it
to `sixos-corner` as a second device, so the corner gesture works from the
touchpad too. A machine with no touch panel starts nothing, which is why
this mixin is harmless on one.

**`sixos-gesture`** is what every gesture actually runs:
`keyboard overview workspace-left workspace-right resize volume-up
volume-down mute hexecute`. Both callers need the indirection — Hexecute
runs its commands through `sh -c`, and lisgd cuts its command at the first
comma — and it means a gesture's meaning lives in one place. `keyboard`
sends wvkbd `SIGRTMIN`, which shows and hides it; `hexecute` holds a
`flock -n -o` so a second Hexecute can't open over the first.

**Hexecute** (draw a shape anywhere, it runs a command) has to be taught the
shapes once: `sixos-hexecute-learn` opens it per command and asks you to
draw each shape three times. They are saved in
`~/.config/hexecute/gestures.json`, a file of yours — copy it into
[`dotfiles/`](../dotfiles) to keep it with the rest.

**`sixos-corner`** ([`sixos-corner.c`](../mixins/touchscreen/sixos-corner.c))
is ours, because nothing else does this: it reads the touchscreen's event
device directly (you are in `_input`, from [`base`](#base)) and holds Super
on a virtual keyboard for as long as your finger is in the corner. That
turns the corner into the modifier a touchscreen hasn't got, and is why
`touch_enable_mouse_emulation` and the mango patch below are both needed:
mango's `mousebind=SUPER,btn_left,moveresize` wants a *button*, and without
them the second finger went to the program instead.

**Three programs are built here**, in
[`packages.nix`](../mixins/touchscreen/packages.nix), because nixpkgs hasn't
got them in a usable form:

| | why |
| --- | --- |
| `wvkbd` | nixpkgs' own plus `--side-margin`, which upstream has no equivalent of. wvkbd fills the edge it is anchored to, so on a 1920-wide panel the keys come out wide and flat; the margin narrows it, and has to come off the width wvkbd *lays out for* as well, or it spins in a hide/show loop |
| `sixos-corner` | ours ([above](#touchscreen)); its two Wayland protocols are taken from wvkbd's `proto/`, which carries the same pair |
| `hexecute` | [m31-galaxy/Hexecute](https://github.com/m31-galaxy/Hexecute), a Go program, from a pinned commit, wrapped so its EGL finds Mesa's driver (sixos has no `/run/opengl-driver`) |

`lisgd`, the edge swipes, is in nixpkgs as it is. mango itself is the
[`desktop`](#desktop) mixin's — including the patch that lets a touch count
as a click in the overview and while Super is held, which is in mango
unconditionally so that every host shares one build.

**`/etc/mango/touchscreen.conf`** is this mixin's only file:
`touch_enable_mouse_emulation=1` (mango has it off; `touch_enable` is its
default already and is written out anyway, so that turning the touchscreen
off means leaving the mixin out rather than trusting a default to stay what
it is) and `exec-once=sixos-touch`. The
[`desktop`](#desktop) mixin puts a `source=` line for it at the end of
`/etc/mango/sixos.conf` when the host has this mixin, so your own
`~/.config/mango/config.conf` reaches it through the chain it already has
and there is nothing to add by hand.

## `touchscreen`

[`mixins/touchscreen/default.nix`](../mixins/touchscreen/default.nix) ·
[`packages.nix`](../mixins/touchscreen/packages.nix) ·
[`sixos-corner.c`](../mixins/touchscreen/sixos-corner.c) · needs `desktop`

What makes a touch panel usable on its own. mango takes touches with or
without this mixin (and a drawing tablet's pen, which is what the
[`art`](#art) mixin cares about); what is missing without it is anything
that *interprets* a touch — there is no on-screen keyboard, no swipe does
anything, and a tap on a program that has no touch support of its own does
nothing, because `touch_enable_mouse_emulation` is off. Leave it out of a
machine with no touch panel and the desktop is keyboard, touchpad and mouse,
with nothing of this in its `sw`.

| setting | default | what it is |
| --- | --- | --- |
| `touchscreen-keyboard` | `{ }` — wvkbd's own size: a keyboard the full width of the screen | the on-screen keyboard, for the screen it is drawn on: `{ side-margin = 165; height = 240; font = "Iosevka 18"; }`. Any attribute left out keeps wvkbd's default; a misspelled one is an error |
| `touchscreen-corner-size` | `44` | how many pixels square the top-left corner key is (about a fingertip) |

**What a finger can do.**

| gesture | does |
| --- | --- |
| swipe in from the right | next workspace |
| swipe in from the left | previous workspace |
| swipe in from the bottom | mango's overview |
| tap the top-left corner | open Hexecute |
| hold the top-left corner | Super: a second finger anywhere drags a window |
| hold the corner + tap two fingers | copy |
| hold the corner + tap three fingers | paste |
| a shape you taught Hexecute | whatever you taught it to run |

**`sixos-touch`** is the one program mango starts (`exec-once`, so it has
mango's environment), and it starts the rest: `wvkbd` hidden, `sixos-corner`
once, and one `lisgd` per touchscreen with the three edge swipes. It finds
the touchscreens itself in `/sys/class/input`: a device that is *direct* (a
screen, not a pad), reports multitouch positions, and is not a pen. It also
finds the touchpad the same way (a *pointer* with multitouch), and passes it
to `sixos-corner` as a second device, so the corner gesture works from the
touchpad too. A machine with no touch panel starts nothing, which is why
this mixin is harmless on one.

**`sixos-gesture`** is what every gesture actually runs:
`keyboard overview workspace-left workspace-right resize volume-up
volume-down mute hexecute`. Both callers need the indirection — Hexecute
runs its commands through `sh -c`, and lisgd cuts its command at the first
comma — and it means a gesture's meaning lives in one place. `keyboard`
sends wvkbd `SIGRTMIN`, which shows and hides it; `hexecute` holds a
`flock -n -o` so a second Hexecute can't open over the first.

**Hexecute** (draw a shape anywhere, it runs a command) has to be taught the
shapes once: `sixos-hexecute-learn` opens it per command and asks you to
draw each shape three times. They are saved in
`~/.config/hexecute/gestures.json`, a file of yours — copy it into
[`dotfiles/`](../dotfiles) to keep it with the rest.

**`sixos-corner`** ([`sixos-corner.c`](../mixins/touchscreen/sixos-corner.c))
is ours, because nothing else does this: it reads the touchscreen's event
device directly (you are in `_input`, from [`base`](#base)) and holds Super
on a virtual keyboard for as long as your finger is in the corner. That
turns the corner into the modifier a touchscreen hasn't got, and is why
`touch_enable_mouse_emulation` and the mango patch below are both needed:
mango's `mousebind=SUPER,btn_left,moveresize` wants a *button*, and without
them the second finger went to the program instead.

**Three programs are built here**, in
[`packages.nix`](../mixins/touchscreen/packages.nix), because nixpkgs hasn't
got them in a usable form:

| | why |
| --- | --- |
| `wvkbd` | nixpkgs' own plus `--side-margin`, which upstream has no equivalent of. wvkbd fills the edge it is anchored to, so on a 1920-wide panel the keys come out wide and flat; the margin narrows it, and has to come off the width wvkbd *lays out for* as well, or it spins in a hide/show loop |
| `sixos-corner` | ours ([above](#touchscreen)); its two Wayland protocols are taken from wvkbd's `proto/`, which carries the same pair |
| `hexecute` | [m31-galaxy/Hexecute](https://github.com/m31-galaxy/Hexecute), a Go program, from a pinned commit, wrapped so its EGL finds Mesa's driver (sixos has no `/run/opengl-driver`) |

`lisgd`, the edge swipes, is in nixpkgs as it is. mango itself is the
[`desktop`](#desktop) mixin's — including the patch that lets a touch count
as a click in the overview and while Super is held, which is in mango
unconditionally so that every host shares one build.

**`/etc/mango/touchscreen.conf`** is this mixin's only file:
`touch_enable_mouse_emulation=1` (mango has it off; `touch_enable` is its
default already and is written out anyway, so that turning the touchscreen
off means leaving the mixin out rather than trusting a default to stay what
it is) and `exec-once=sixos-touch`. The
[`desktop`](#desktop) mixin puts a `source=` line for it at the end of
`/etc/mango/sixos.conf` when the host has this mixin, so your own
`~/.config/mango/config.conf` reaches it through the chain it already has
and there is nothing to add by hand.

## `helium`

[`mixins/helium/default.nix`](../mixins/helium/default.nix) · needs `desktop`

[Helium](https://helium.computer), and the default browser whenever the host
has this mixin. A Chromium fork with the Google services taken out, and the
browser here that plays DRM-protected streams (Netflix, Spotify, Disney+,
Amazon Prime).

**Widevine.** Helium's builds carry the support but no CDM -- Google's
library may not be redistributed -- so Helium fetches it the way Firefox
does: the first DRM site asks ("Allow ... to play protected content?"),
allowing it downloads the CDM into your profile, and refusing downloads
nothing. Afterwards it is in
`helium://settings/content/protectedContent`, per site, together with the
switch that deletes the CDM again. Nothing here is declarative and nothing
unfree is allowed in [`lib/sources.nix`](../lib/sources.nix): Helium
refuses to load a CDM it did not install itself, so the prompt is the only
way in.

**The package.** nixpkgs has no Helium, and a source build is a Chromium
build, so [`package.nix`](../mixins/helium/package.nix) takes upstream's own
prebuilt release and pins it by hash -- like `art`'s Septabee. It is a
prebuilt Chromium, so the binaries get `patchelf`'d onto this stdenv's glibc
and a wrapper puts every library Chromium `dlopen`s in `LD_LIBRARY_PATH`.
One of them is not nixpkgs' choice: `libudev-zero` rather than systemd's
libudev, because sixos runs mdevd and systemd's libudev would report no
devices at all (the same reason mango is wrapped with it in
[`session.nix`](../mixins/desktop/session.nix)). The version and the command
that prints a new hash are at the top of that file.

## `firefox`

[`mixins/firefox.nix`](../mixins/firefox.nix) · needs `desktop`

Firefox, and the default browser if the host has no `helium`. It plays
DRM-protected streams (Netflix, Spotify, Disney+): the first such site asks
to enable DRM and Firefox fetches Google's Widevine itself.

## `qutebrowser`

[`mixins/qutebrowser.nix`](../mixins/qutebrowser.nix) · needs `desktop`

A keyboard-driven browser, and the default one if there is no Helium and
no Firefox. It cannot play DRM-protected streams.

It comes wrapped with the en-US dictionary (turn it on with
`:set spellcheck.languages '["en-US"]'`) and alongside `mpv` and `yt-dlp`
for videos (`;v` on a link, or `:spawn mpv {url}`), the GStreamer plugin
sets, `hunspell` with its en-US dictionary for other programs, and
`nss.tools` (`certutil`, for importing certificates). The PDF viewer and ad
blocker are already part of nixpkgs' qutebrowser.

## `apps`

[`mixins/apps.nix`](../mixins/apps.nix)

KeePassXC (passwords). On a host that also has [`desktop`](#desktop) it is
more than one of the programs: it is the machine's
[keyring](#the-keyring). Dropping this mixin leaves that host with none.

## `discord`

[`mixins/discord.nix`](../mixins/discord.nix)

Discord, the ordinary Electron client. No profile lists it, because it
isn't free software: a host asks for it by name, and
[`lib/sources.nix`](../lib/sources.nix) allows it. It runs on Wayland
through the `NIXOS_OZONE_WL` that [`desktop`](#desktop) sets.

## `discord-phoenix`

[`mixins/discord-phoenix.nix`](../mixins/discord-phoenix.nix) · needs
`desktop`

**Discord Phoenix**, Discord's rewrite of the desktop client in Rust (on
GPUI): no Electron, no Chromium, no web app inside it. It is still a
development build, and Discord gates it to the accounts it has let in —
which is what the package patches out. `slave1` has it; it does not replace
[`discord`](#discord)'s Electron one, so both are installed and `discord` is
still there when a Phoenix build breaks. They do break: it is an unfinished
client that changes without notice.

| setting | default | what it is |
| --- | --- | --- |
| `discord-phoenix-fhs` | `true` | run it inside a `buildFHSEnv` — a private namespace that looks like an ordinary Linux system, which is what the official client expects. `false` builds the lighter `autoPatchelfHook` version instead, which is patched to find its libraries in the store |
| `discord-phoenix-experiments` | `false` | the patcher is run with `--no-experiments`, so Phoenix's *Experiments* setting stays off. `true` lets it enable that setting |

**It comes from its own repository**,
[nix-discord-phoenix-patched](https://github.com/Nishimara/nix-discord-phoenix-patched),
pinned in [`pins.json`](../pins.json) like every other external source,
along with
[DiscordPhoenixPatcher](https://github.com/Vendicated/DiscordPhoenixPatcher),
which it takes as an input of its own. The build fetches Discord's own
Phoenix archive (`development.dl2.discordapp.net`, against the hash pinned
upstream) and runs the patcher over it, offline, to rewrite the account gate
out of the host binary; it then compares the result with the pristine archive
and fails if the binary came out unchanged, so an upstream patcher that
silently stops working cannot ship an unpatched build. The patcher is
TypeScript run straight by `nodejs_24` — no `node_modules`, so there is
nothing to vendor. There is nothing to put in the Nix store by hand, and
`sixos-rebuild switch --update` moves to a newer Phoenix with the rest of the
pins (the repository refreshes its pins hourly and only commits once every
platform builds and verifies).

Like [`art`](#art)'s Septabee it is built with *our* nixpkgs: the mixin
calls the package directory with `desktop-pkgs`, so upstream's `flake.nix`
— and the nixpkgs it pins — is never used. The Nix code there is MIT;
Phoenix itself is not free software, so
[`lib/sources.nix`](../lib/sources.nix) allows `discord-phoenix` by name,
next to `claude-code`, `discord` and `septabee`. There is no binary cache
for it, so each machine downloads Discord's archive (about 340 MB) and
patches it itself.

**GStreamer** is the media side of Phoenix: its host and media helpers
`dlopen` GStreamer and find plugins through `GST_PLUGIN_SYSTEM_PATH_1_0` —
that is what encodes and decodes video for a call, a camera or a shared
screen. The package brings its own plugins, which inside the FHS sandbox are
`/usr/lib/gstreamer-1.0` and come first. This mixin installs the same sets
(base, good, bad and libav) into `sw` for the two cases that are left: the
`discord-phoenix-fhs = false` build, which takes its plugins from the
system, and the session's own `GST_PLUGIN_SYSTEM_PATH_1_0`
(`/run/current-system/sw/lib/gstreamer-1.0`, set by
[`session.nix`](../mixins/desktop/session.nix) and kept — appended — inside
the sandbox). Until now the only mixin putting anything there was
[`qutebrowser`](#qutebrowser), which is not something Phoenix should depend
on; they are the same store paths, so a host with both installs them once.

Phoenix keeps its token in a *secret store* — on Linux the Secret Service on
the session bus, which here is KeePassXC ([the keyring](#the-keyring), from
[`apps`](#apps)). It carries a file-based fallback too, so a host without a
keyring has not been tried; if it ever asks for your login again and again,
that is where to look first.

## `dotfiles`

[`mixins/dotfiles.nix`](../mixins/dotfiles.nix) · listed by `profiles.personal`

Your own configuration files, from [`dotfiles/`](../dotfiles), on every
machine. Each `dotfiles/<program>` becomes
`/run/current-system/etc/dotfiles/<program>`, and `~/.config/<program>` a
link to it — so they change with every `sixos-rebuild switch`, and roll back
with it too.

This mixin is only that mechanism, which is why it stays useful to someone
who puts their own files in `dotfiles/`. The files in there are mine, and so
taste, so it is [`profiles.personal`](mixins.md#function-and-taste) that
lists it rather than `profiles.laptop`.

There are six: `helix` (also root's, for `doas hx`), `foot` (the terminal),
`mango` (the compositor, which `source=`s `/etc/mango/sixos.conf`),
`instantmenu` (the menu's font and colours, [the menu](#the-menu)),
`mako` (notifications) and `zsh` (the prompt and Helix's keys, read as
`$ZDOTDIR/.zshrc` — [`zsh`](#zsh), [`personal`](#personal)).

| setting | default | what it is |
| --- | --- | --- |
| `dotfiles` | you get every directory in `dotfiles/`, root gets `helix` | `{ me = [ "helix" "foot" ]; root = [ "helix" ]; }` |
| `dotfiles-live` | `[ ]` | which of them you edit live, from the clone: `[ "zsh" ]` |

To change one: edit it in `dotfiles/` and `sixos-rebuild switch`. The links
are read-only, so a program that writes its own configuration (KeePassXC,
Syncthing) does not belong in here.

**Live ones.** A program named in `dotfiles-live` skips the rebuild: its
`~/.config/<program>` links to `/etc/sixos/dotfiles/<program>` — the clone
this machine is built from, which the [`base`](#base) mixin's
`sixos-config-owner` target makes yours at every boot — so an edit applies
the next time the program reads it. `slave1` has `dotfiles-live = [ "zsh" ]`:
an alias added to `.zshrc` is there in the next shell, and
`source ~/.config/zsh/.zshrc` puts it in the one you are in. git is the
history; commit when it's right.

What you give up is that the file is no longer part of the system: a
`--rollback` does not take it back, and a bad edit stays bad until you fix
it. So only *your* user gets live links — root always reads the generation,
which is why a half-finished edit cannot follow you into a root shell — and a
machine whose clone isn't at `/etc/sixos` falls back to the generation's copy
rather than leaving a dangling link. It is always directories that are
linked, never single files: a program that saves by writing a temporary file
and renaming it would replace a linked file, but cannot touch a linked
directory ([roadmap](roadmap.md#5-dotfiles-live-with-a-generated-layer)).

A real file or directory already at `~/.config/<program>` is moved aside to
`~/.config/<program>.before-dotfiles` once, never deleted. A user with no
home directory yet is skipped. Naming a program that has no directory in
`dotfiles/` — in `dotfiles` or in `dotfiles-live` — is an evaluation error,
not a silent miss.

The links are made by the `dotfiles` oneshot, which `sixos-rebuild switch`
re-runs ([above](#every-target)), so a directory added to `dotfiles/`, or a
program moved to `dotfiles-live`, is linked by that switch rather than at
the next boot.

It adds one program, `awww`, which is what mango's `exec-once` — in
`dotfiles/mango` — starts for wallpapers (`awww img FILE`).

The ly login screen's look used to be in here. It is a default rather than a
file, so it moved to [`personal`](#personal).

## `syncthing`

[`mixins/syncthing.nix`](../mixins/syncthing.nix)

Syncthing keeps folders in sync between your machines (and your phone),
directly, with no server in between. It runs as you, from boot
([`modules/sy/syncthing`](../modules/sy/syncthing)); set it up at
<http://127.0.0.1:8384>. The command line is `syncthing cli ...`.

Reads `username` — that's who it runs as.

## `dev`

[`mixins/dev.nix`](../mixins/dev.nix)

Programming: Helix with the language servers for Rust and C, both
toolchains, debuggers, and Claude Code.

| program | note |
| --- | --- |
| `hx` | Helix; `hx --health rust` and `hx --health c` show what it found |
| `cargo`, `rustc`, `clippy`, `rustfmt` | from nixpkgs — rustup's downloaded toolchains don't run here, there is no `/lib64/ld-linux.so` |
| `rust-analyzer` | wrapped with `RUST_SRC_PATH`, since nixpkgs' rustc has no `rust-src` component |
| `taplo` | the TOML language server, for `Cargo.toml` |
| `cc`, `make`, `cmake`, `pkg-config` | gcc, which is also the linker cargo uses |
| `clangd`, `clang-format`, `clang-tidy`, `bear` | `bear -- make` writes the `compile_commands.json` clangd wants |
| `gdb`, `lldb` | Helix's `:debug-start` uses `lldb-dap` |
| `claude` | Claude Code |
| `lazygit`, `python3`, `ruff`, `stylua`, `love` | what `dotfiles/helix`'s keys and formatters run |

Libraries for C, or for Rust crates that link against C, are deliberately
not installed system-wide, as usual with Nix. Use a shell that has them:
`nix-shell -p openssl pkg-config`.

## `zsh`

[`mixins/zsh.nix`](../mixins/zsh.nix) · after `base`

Zsh as your login shell. **Function only**: the shell, and the three files
that make a zsh on this system behave like a shell at all. The prompt and
Helix's keybindings are taste and live in
[`profiles.personal`](mixins.md#function-and-taste) —
[`dotfiles/zsh/.zshrc`](../dotfiles/zsh/.zshrc) and
[`personal`](#personal). Without them this mixin still gives you a working
zsh: completion, a history, and zsh's own `%m%#` prompt.

| setting | default | what it is |
| --- | --- | --- |
| `zsh-login-shell` | `true` | whether zsh is your login shell. `false` only installs it (`zsh` starts it); `/etc/passwd` keeps bash |

**The `/etc` files.** Zsh reads none of bash's: no `/etc/profile`, no
`~/.bashrc`. Its own global files go in `/etc`, each a link into
`/run/current-system` (the `zsh-etc` target), so they follow every switch:

| file | read by | what it does |
| --- | --- | --- |
| `/etc/zshenv` | every zsh, first of all | sets `ZDOTDIR` to `~/.config/zsh`, where [`dotfiles`](#dotfiles) links `dotfiles/zsh` — so `$ZDOTDIR/.zshrc` is my file, and on a host without that mixin there is simply nothing there. Nothing else goes in here: a script, or a shell started inside `nix-shell`, must not have its `PATH` rewritten under it. (nixpkgs' zsh has a compiled-in `zshenv` of its own, in the store, whose only job is to source this one.) |
| `/etc/zprofile` | a *login* shell | sources `/etc/profile` in `sh` emulation: `PATH`, `XDG_DATA_DIRS`, the certificates, `NIX_PATH`, `LANG`. Without it a zsh login on the console would have no `PATH` at all. A desktop login doesn't go through it — the session's environment comes from `mango-session` ([`desktop`](#desktop)) |
| `/etc/zshrc` | every *interactive* zsh, before `$ZDOTDIR/.zshrc` | completion and a history file. Not taste: a shell with no completion and no history is a worse shell, not a plainer one — and anything in `$ZDOTDIR/.zshrc` overrides it |

**What `/etc/zshrc` sets up.** `compinit`, and then the completion any zsh
user would want:

| | |
| --- | --- |
| Tab, then Tab again | complete, then walk the matches with the arrow keys (`menu select`) |
| what counts as a match | any case; a word you are in the middle of (`--colo` → `--color`, with `complete_in_word`); and a missing prefix before a `.`, `_` or `-` (`cfg` → `my-cfg`) |
| how they are shown | in labelled groups — files, options, parameters — with the labels in bold, rather than one undifferentiated list |
| the slow ones | cached (`use-cache`), since completions a program ships (git, cargo, nix) take a moment to work out |

The *look* of typing — the greyed-out suggestion from your history, a command
red until it exists — is not here: those are plugins, and taste
([`personal`](#personal)).

Nothing writes next to `$ZDOTDIR/.zshrc` — a link into the generation, or
into the git clone where it is live ([`dotfiles-live`](#dotfiles)), and a
generated dump belongs in neither: the history is
`~/.local/share/zsh/history` and compinit's dump `~/.cache/zsh/zcompdump`.

Root keeps busybox `ash` (sixos's default) and bash: a broken
`~/.config/zsh` must never be able to lock you out of a root shell.

## `personal`

[`mixins/personal.nix`](../mixins/personal.nix) · after `desktop`

My defaults — the ones that are not configuration files. With
[`dotfiles`](#dotfiles) it makes up
[`profiles.personal`](mixins.md#function-and-taste), which my hosts list
last and anyone else leaves out.

| what | note |
| --- | --- |
| **Helix's keys in the command line** | [zsh-helix-mode](https://github.com/Multirious/zsh-helix-mode): modes (normal, select, insert), selections and multi-cursor, registers, `y`/`p` through the system clipboard, undo with its selection history, `Alt+Enter` for multi-line editing — the editor you already use, at the prompt. Pinned in [`pins.json`](../pins.json) and built from its own `default.nix`; it goes into `sw`, and `dotfiles/zsh/.zshrc` sources it from `/run/current-system/sw/share/zsh-helix-mode/`. Only on a host that has [`zsh`](#zsh) (`has-mixin`) |
| **The rest of the line, greyed out** | [zsh-autosuggestions](https://github.com/zsh-users/zsh-autosuggestions): what you typed last time, suggested as you type; a right arrow (or `l` in normal mode) takes it. It knows nothing of Helix's keys on its own, so `.zshrc` tells it which of them move the cursor (`ZSH_AUTOSUGGEST_ACCEPT_WIDGETS`) and which replace the line (`..._CLEAR_WIDGETS`) — the lists are zsh-helix-mode's own compatibility note. Accepting a word at a time is left out on purpose: it stops one character short |
| **A command red until it exists** | [zsh-syntax-highlighting](https://github.com/zsh-users/zsh-syntax-highlighting): also unclosed quoting, and paths that are really there. It must be sourced *after* zsh-helix-mode and then hand the selection highlight back with `zhm-add-update-region-highlight-hook`, or typing over a selection shows no selection |
| **The ly look** | the colour-mixing animation, the big clock, `vi_mode`, the box title. Only if the host has [`desktop`](#desktop), and it only fills in: the host's own `ly-settings` wins, and so does what another mixin already asked for — [`fingerprint`](#fingerprint)'s `allow_empty_password`, for instance |

| setting | default | what it is |
| --- | --- | --- |
| `ly-settings` | `{ }` | extra `/etc/ly/config.ini`, which wins over the look above |

The prompt is `⌠~⌡ †`, the dagger magenta after a command that worked and
red after one that failed; it is in
[`dotfiles/zsh/.zshrc`](../dotfiles/zsh/.zshrc), which also sources the three
zsh plugins — in that order, which is the one their own documentation asks
for: Helix keys, then suggestions, then highlighting last of all. That file
is live ([`dotfiles-live`](#dotfiles)), so the wiring is yours to change
without a rebuild; each `source` is guarded by a test, so a machine without
this mixin falls through them. The clipboard keys use `wl-copy` and `wl-paste`, which
[`desktop`](#desktop) installs; with no Wayland session the plugin leaves
them empty and yanks stay in its own registers.

## `art`

[`mixins/art/default.nix`](../mixins/art/default.nix)

Krita (painting), GIMP (images), Blender (3D) and
[Septabee](https://septabee.nekoweb.org/). Both laptops here have it:
`slave1` and `falcon` are both for drawing on the go.

| setting | default | what it is |
| --- | --- | --- |
| `septabee-variant` | `"linux-offline"` | which of upstream's two builds: `"linux-offline"` — everything included, about 30 MB, and no network of its own, which is the point on a laptop used away from home — or `"linux"`, smaller but it downloads the rest the first time you run it. Any other value is an evaluation error |

**Septabee comes from its own repository**,
[septabee-nix](https://github.com/MaezrFulldive/septabee-nix), pinned in
[`pins.json`](../pins.json) like every other external source. There is
nothing to add to the Nix store by hand: that package downloads upstream's
own prebuilt Linux build from `downloads.septabee.com`, checks it against
the hash pinned there, and installs it — so a new machine builds Septabee
the way it builds everything else, and `sixos-rebuild switch --update`
moves to a newer Septabee with the rest of the pins. (septabee-nix follows
upstream itself, every few hours, and only pushes a new build to its `main`
once its own tests — including a VM that starts Septabee — have passed.)

It is built with *our* nixpkgs: the mixin passes `desktop-pkgs` in, so no
second nixpkgs is fetched. Upstream publishes no license for Septabee, so
septabee-nix marks it `unfree` and
[`lib/sources.nix`](../lib/sources.nix) allows `septabee` and
`septabee-unwrapped` by name, next to `claude-code` and `discord`.

It runs in a `buildFHSEnv` — a private namespace that looks like an ordinary
Linux system — because Septabee unpacks helper programs into
`~/.cache/septabee` and runs them, and they expect
`/lib64/ld-linux-x86-64.so.2` and libraries in `/usr/lib`. The package also
installs a `.desktop` entry, so Septabee is in the launcher (Alt+Space) and
not only on `$PATH`.

Septabee's setup screen checks for a **realtime thread priority**, which it
can only get if your login session allows it. That is a property of the
system, not of this package, and the [`sound`](#sound) mixin is what grants
it: `rtprio` and `memlock` for the `_audio` group, raised on the session at
login. `setcap` on Septabee's own binary — the obvious-looking fix — cannot
work, because Septabee runs inside `buildFHSEnv`'s bubblewrap sandbox and an
unprivileged `bwrap` makes its own user namespace, which costs it
`PR_SET_NO_NEW_PRIVS` and makes file capabilities inert.

The ceiling has to be **99**, not the 95 limits.conf examples show:
Septabee's check runs `septabee-sounds --realtime-poke`, which asks for
`RLIMIT_RTPRIO` 99 outright — higher than the 83 it then runs its audio
threads at — and from 95 that is a hard-limit raise, needing
`CAP_SYS_RESOURCE`. [`sound`](#sound) has the full account; the package
carries the numbers in `septabee.passthru.realtime`, which this mixin reads
rather than repeating.

So a machine with `art` but no `sound` gets no realtime priority. That is
not an error — Krita, GIMP and Blender don't care, and Septabee runs
regardless, it only says so on its setup screen — so this mixin only
*warns* when `sound` is missing, rather than refusing to build. To check,
in a fresh login:

```
ulimit -H -r     # want 99
```

mango 0.16 passes a drawing tablet's pen — pressure and tilt — to programs
that speak the tablet protocol, which Krita does; it hasn't been tried here
yet. Map the pen to the screen it draws on with a `monitor` device rule in
mango's config. The touch *panel* is the [`touchscreen`](#touchscreen)
mixin's business, not this one's.

## `fingerprint`

[`mixins/fingerprint.nix`](../mixins/fingerprint.nix) ·
after `network` and `desktop`

Both laptops here have a reader, so this mixin is in
[`profiles/laptop.nix`](../profiles/laptop.nix). Which *driver* it builds is
still per-machine: `falcon`'s Yoga 260 reader is one stock libfprint
supports and says nothing, `slave1`'s X280 reader is not, and sets
`fingerprint-driver = "validity"` in its host file.

Logging in with a finger at ly: leave the password empty, press Enter, touch
the reader within ten seconds. Typing the password still works as it did.

Enroll a finger first — as you, no `doas` needed:

```sh
fprintd-enroll             # the right index finger; -f left-thumb ...
fprintd-verify             # try it
fprintd-list $USER         # which fingers are enrolled
```

| setting | default | what it is |
| --- | --- | --- |
| `fingerprint-driver` | `"stock"` | `"stock"`: nixpkgs' libfprint, for [the readers it supports](https://fprint.freedesktop.org/supported-devices.html). `"validity"`: libfprint with the validity/VCSFW driver, for the ThinkPad X280 (`06cb:009a`) and other Synaptics/Validity readers stock libfprint lacks ([thinkpadx280-fprintd](https://github.com/MaezrFulldive/thinkpadx280-fprintd), pinned in `pins.json`) |

Any other value is an evaluation error, and so is using this mixin without
[`network`](#network), which it asserts: fprintd and polkit talk over the
D-Bus **system** bus, which `network` creates. It adds both of them to that
target, and starts `polkit` (after `dbus`) and `fprintd` (after both) from
[`modules/po/polkit`](../modules/po/polkit) and
[`modules/fp/fprintd`](../modules/fp/fprintd).

Two things it has to work around:

- **polkit.** The default fprintd rules only let someone "at the machine"
  enroll, and polkit can't tell who that is without logind. So the mixin
  ships a rule allowing *your* user to enroll and verify without a password.
  Enrolling for somebody else still needs root (`doas fprintd-enroll <user>`).
  It also creates the `polkituser` account, uid 59001, because nixpkgs
  builds polkitd to drop to that user, and site users here must have uids
  between 1000 and 59999.
- **PAM.** With [`desktop`](#desktop) it replaces `/etc/pam.d/ly`: the
  password first (`pam_unix`, `sufficient`, no delay), then the fingerprint
  (`pam_fprintd`, `sufficient`, `timeout=10`), then deny. That's the
  empty-password-then-touch flow — and the reason this mixin must come after
  `desktop`, which writes the plain `/etc/pam.d/ly`.

## `sshd`

[`mixins/sshd.nix`](../mixins/sshd.nix)

sshd with `PasswordAuthentication no` — keys only, never passwords. Another
machine logs in as root with the key given to the installer's `--ssh-key`
(in `/root/.ssh/authorized_keys`) and pushes updates
([multiple-machines.md](multiple-machines.md#pushing-updates-from-one-machine-to-another)).

[`base`](#base) removes the `sshd` sixos starts by default, so this mixin is
what turns it on — a machine without it has no sshd at all.

It is the one mixin that adds something to compile: sixos's sshd service
builds its own openssh.

---

## Adding to a mixin, or leaving it out

Nothing here is a switch to flip. To get a machine that differs from one of
these, either leave the mixin out of the host's list and write what you want
in an inline mixin, or list it and override the part you don't want *after*
it, in the same list:

```nix
  mixins = profiles.laptop ++ [
    # zram: 25% of RAM instead of base's 50%
    ({ host, ... }: {
      targets.zram.__assign = host.services.zram { size-percent = 25; };
    })
    # and no Syncthing on this one, even though the laptop profile has it
    { targets = t: builtins.removeAttrs t [ "syncthing" ]; }
  ];
```

Programs are harder to take back than targets: `sw` is one `buildEnv`, and
removing something from it means filtering its `paths`
(`sw.__input.paths = ps: builtins.filter f ps;`) and recognising the right
derivation in that list. Leaving the mixin out and appending the parts you
do want with `sw.__input.paths.__append` is usually the shorter way.

[Writing a mixin of your own](mixins.md#writing-a-mixin) · [what a target
is](sixos-for-nixos-users.md#services-and-targets) · [the infusion
sugars](sixos-for-nixos-users.md#infusions-instead-of-modules)
