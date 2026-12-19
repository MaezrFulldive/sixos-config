# Changing your system

Your whole system is described in `/etc/sixos`, a git repository that belongs
to you. You change a file and run `sixos-rebuild switch`. New here? Read the
[user guide](user-guide.md) first.

## Host files

Each machine has a file in `hosts/`, named after it:

```nix
{ mixins, profiles, ... }:

{
  settings = {
    username = "me";
    timezone = "Europe/Berlin";
    packages = pkgs: with pkgs; [ thunderbird ];
  };

  mixins = profiles.laptop ++ (with mixins; [ dev (package "firefox") ]);
}
```

**Settings** are choices. **Mixins** are the pieces the machine is made of,
one file each in `mixins/`. A **profile** is a list of mixins that several
machines share.

| profile | what's in it |
| --- | --- |
| `common` | `base` `boot-uefi` `network` `rescue-tools` |
| `laptop` | `common`, and `sound` `desktop` `touchscreen` `qutebrowser` `apps` `syncthing` `fingerprint` |
| `server` | `common`, and `sshd` |
| `personal` | my own config files and colours; leave it out for the programs' defaults |

Order matters: if two mixins set the same thing, the later one wins. So
`base` is first and your own additions are last.

## Mixins

| mixin | what you get |
| --- | --- |
| `base` | users, the clock, Nix, `sixos-rebuild`; every machine needs it |
| `boot-uefi` | GRUB, the kernel, firmware |
| `network` | Wi-Fi and wired networks |
| `rescue-tools` | enough to repair the machine from its console |
| `sound` | makes the sound cards work |
| `desktop` | the login screen, mango, the menu, files (nnn), screenshots, notifications |
| `touchscreen` | an on-screen keyboard and gestures |
| `fingerprint` | log in and unlock with a finger |
| `apps` | KeePassXC |
| `syncthing` | file sync |
| `qutebrowser` | qutebrowser, with mpv, yt-dlp and spell checking |
| `dev` | Helix, Rust, C, Claude Code |
| `art` | Krita, GIMP, Blender, Septabee |
| `zsh` | zsh as your login shell |
| `sshd` | log in from another machine, with a key |
| `dotfiles` | links config files from `dotfiles/` into `~/.config` |
| `(package "firefox")` | one program, by its name in nixpkgs; a dotted name reaches inside: `(package "gst_all_1.gstreamer")` |
| `(dotfile "foot" "live")` | what happens to one program's config files: `"untracked"` (the default), `"locked"` or `"live"`; needs `dotfiles` |
| `personal` | my shell, nnn keys and login screen |

## Settings

Only `username` is required. A setting with a misspelled name is ignored, so
check the spelling if nothing happens.

| setting | default | |
| --- | --- | --- |
| `username` | | your user name |
| `uid` | `1000` | your user number |
| `packages` | none | more programs: `pkgs: with pkgs; [ mpv ]` |
| `timezone` | `"UTC"` | `"America/New_York"` |
| `keyboard-layout`, `keyboard-variant` | `"us"` | `"de"`, `"nodeadkeys"` |
| `console-keymap` | like `keyboard-layout` | if the login screen needs another name: `"de-latin1"` |
| `locale` | `"en_US.UTF-8"` | language and formats |
| `root-disk-modules` | `[ "nvme" ]` | the disk's drivers; SATA: `[ "ahci" "sd_mod" ]` |
| `console` | `tty2` with a desktop | where boot messages go: `{ device = "tty1"; }` |
| `session-commands` | none | programs to start when you log in: `[ "waybar" ]` |
| `menu-idle` | `{ lock = 10; screen-off = 12; }` | minutes until the screen locks and turns off; 0 is never |
| `menu-laptop` | `true` | `false` if there's no battery |
| `menu-keepassxc-database` | the first one found | which database `Super+K` opens |
| `ly-settings` | none | for the [login screen](https://codeberg.org/fairyglade/ly) |
| `fingerprint-driver` | `"stock"` | `"validity"` for the ThinkPad X280 and similar readers |
| `touchscreen-keyboard` | full width | `{ side-margin = 165; height = 240; }` |
| `touchscreen-corner-size` | `44` | pixels |
| `nnn-settings` | none | `{ trash = true; bookmarks.w = "~/work"; }`; see the top of [`mixins/desktop/nnn-config.nix`](../mixins/desktop/nnn-config.nix) |
| `personal` | [`variables.nix`](../mixins/personal/variables.nix) | change one for this machine: `{ dark-mode = false; }` |
| `dotfiles-root` | `[ "helix" ]` | tracked config files root gets too, read-only |
| `networkmanager-settings` | none | `{ main.dns = "none"; }` |
| `ignored-sound-cards` | `[ "pcsp" ]` | names from `/proc/asound/cards` |
| `zsh-login-shell` | `true` | |
| `septabee-variant` | `"linux-offline"` | or `"linux"` |

## Programs

Find names on <https://search.nixos.org/packages>. The command can differ from
the package: `helix` is started with `hx`.

Software that isn't free is refused until you add its name to the list in
[`lib/sources.nix`](../lib/sources.nix).

To install a program, use `(package "name")` in the mixins, or the `packages`
setting. A few aren't in nixpkgs, so the overlay in `lib/sources.nix` adds
them:

| package | |
| --- | --- |
| `helium` | Chromium without Google; plays DRM streams. The default browser if it's here, then Firefox, then qutebrowser |
| `discord-phoenix` | **unofficial**: Discord's unfinished native client, patched to skip its invitation check; your account is at your own risk. From [discord-phoenix-nix](https://github.com/MaezrFulldive/discord-phoenix-nix) |
| `discord-phoenix-experiments` | the same, with Discord's Experiments settings shown |

Discord itself is `(package "discord")`.

There is no home-manager. Your config files are ordinary files in your home
directory. If you want them in this repository, replace mine in `dotfiles/`
add the `dotfiles` mixin, and a line for each program (one that isn't
installed gets no link):

- `(dotfile "foot" "untracked")`: an ordinary folder, not in this repository.
  The default.
- `(dotfile "foot" "locked")`: read-only; changes need `sixos-rebuild switch`.
  `@nickname@`, `@email@` and the others in
  [`mixins/personal/variables.nix`](../mixins/personal/variables.nix) are filled in.
- `(dotfile "foot" "live")`: edit it without root, and without a rebuild.

## Several machines

Give each one a file in `hosts/`. They all use the same repository, so a
change you push from one reaches the others with
`sixos-rebuild switch --update`.

To build on one machine and send it to another, which needs the `sshd` mixin
and your key in `/root/.ssh/authorized_keys` there:

```sh
nix-build /etc/sixos -A hosts.other.configuration
nix copy --no-check-sigs --to ssh://root@other ./result
ssh root@other "$(readlink -f result)/bin/deploy"
```

## Writing a mixin

A mixin is a function that returns changes to the machine:

```nix
# mixins/gaming.nix
{ host, settings, desktop-pkgs, ... }:

{
  sw.__input.paths.__append = with desktop-pkgs; [ mangohud gamemode ];
  boot.kernel.params.__append = [ "mitigations=off" ];
  targets.earlyoom.__assign = host.services.earlyoom { min-free-percent = 10; };
}
```

Then list `gaming` in a host file. For one machine, put the function in the
list directly, without a file.

You say what to do with each value: `__assign` replaces, `__append` adds to a
list, `__default` only sets it if it's missing. A plain function gets the old
value and returns the new one. These are
[infusions](https://codeberg.org/amjoseph/infuse.nix).

| argument | |
| --- | --- |
| `settings` | from the host file; a new one is just a name you read: `settings.gpu or "amd"` |
| `host` | the finished machine: `host.services`, `host.targets`, `host.users` |
| `desktop-pkgs` | current nixpkgs, for nearly every program |
| `pkgs` | the older nixpkgs that sixos is built on |
| `has-mixin` | `has-mixin "desktop"` tells you whether it's there |
| `has-package` | `has-package "firefox"`: whether `(package ...)` or the `packages` setting installs it |

A program that needs an environment variable gets it from the session, not a
wrapper: `session-env.RUST_SRC_PATH.__assign = "...";`. Your login shells and
the desktop session both have it.

## Writing a service

There's no systemd, so a program that runs in the background needs a small
file: `modules/<first two letters>/<name>/service.nix`.
[`modules/ea/earlyoom/service.nix`](../modules/ea/earlyoom/service.nix) is a
complete example to copy. Look in
[sixos's own services](https://codeberg.org/amjoseph/sixos/src/branch/master/by-name)
first; it may be there already.

`six.mkFunnel` is for a program that keeps running. s6 restarts it when it
stops and keeps its log.

| argument | |
| --- | --- |
| `run.argv` or `run` | the command, or a script. It must stay in the foreground |
| `user`, `group`, `extra-groups` | who it runs as (default root) |
| `env` | its environment, which starts empty |
| `mkdir` | directories to make first: `{ "/var/lib/foo" = "0700"; }` |
| `passthru.after` | services that must be up before it |

`six.mkOneshot` runs a script once at boot. **It must never fail**, or
everything after it doesn't start, so end it with `true`:

```nix
({ host, pkgs, ... }: {
  targets.battery-limit.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "battery-limit" ''
      #!${pkgs.runtimeShell}
      echo 80 > /sys/class/power_supply/BAT0/charge_control_end_threshold
      true
    '';
  };
})
```

There are no timers. Write a service that loops and sleeps.
