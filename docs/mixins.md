# Hosts and mixins

A machine is a file in [`hosts/`](../hosts), named after it. It has two
parts: **settings** (your user name, the disk driver, extra programs) and the
**mixins** it is made of, in order:

```nix
# hosts/slave1.nix
{ mixins, profiles, ... }:

{
  settings = {
    username = "me";
    root-disk-modules = [ "nvme" ];
    packages = pkgs: with pkgs; [ thunderbird ];
  };

  mixins = profiles.laptop ++ (with mixins; [
    dev
    art
  ]);
}
```

`profiles.laptop` is a list of mixins too ([below](#profiles)), and so is
the whole: `with mixins; [ base boot-uefi network ... ]` works as well.

`nix-build /etc/sixos -A hosts.slave1.configuration` builds it, and
`sixos-rebuild switch` builds the host named like the machine it runs on.

## The mixins

Each is a file (or a directory with a `default.nix`) in
[`mixins/`](../mixins). The settings a mixin reads are listed at its top.
One line each below; [every mixin in detail](mixins-reference.md) has a
section per mixin, with the defaults of its settings, the services it
starts, and what it needs from the others.

| mixin | what it is | settings it reads |
| --- | --- | --- |
| [`base`](../mixins/base/default.nix) | the package sets, `sw` (the system's programs), `/etc`, your user and root, doas, the clock (chrony), zram swap, the nix-daemon, `sixos-rebuild`. **First in every list.** | `username`, `uid`, `packages`, `locale`, `timezone`, `keyboard-layout`, `keyboard-variant`, `console-keymap` |
| [`boot-uefi`](../mixins/boot-uefi.nix) | GRUB (UEFI) on the `ESP` partition, the root on the `sixos` partition, the kernel and firmware: the disk layout the installer makes | `root-disk-modules`, `console` |
| [`network`](../mixins/network.nix) | NetworkManager (`nmtui`), wpa_supplicant, the D-Bus system bus | `networkmanager-settings` |
| [`rescue-tools`](../mixins/rescue-tools.nix) | git, curl, ssh, rsync, w3m, tmux, disk tools ... enough to repair the machine from its own console | |
| [`sound`](../mixins/sound.nix) | tells libudev that the sound cards are ready, which is all PipeWire needs to find them (there is no udevd to do it); the programs come with `desktop` | `ignored-sound-cards` |
| [`desktop`](../mixins/desktop/default.nix) | ly on tty1 starting mango, with foot, sound, notifications (mako), Iosevka as the monospace font, screenshots, clipboard history, portals, the keyring (KeePassXC, with the `apps` mixin), an ssh-agent ([`session.nix`](../mixins/desktop/session.nix)), and the menu: the launcher, emoji and kaomoji, passwords, the window switcher, saved window layouts, lock/log out/power off, the power profiles ([`menu/`](../mixins/desktop/menu/default.nix)) | `session-commands`, `ly-settings`, `menu-laptop`, `menu-idle`, `menu-keepassxc-database` |
| [`touchscreen`](../mixins/touchscreen/default.nix) | what makes a touch panel usable on its own: an on-screen keyboard (wvkbd), edge swipes (lisgd), the top-left corner as a modifier key (`sixos-corner`), Hexecute (draw a shape to run a command) | `touchscreen-keyboard`, `touchscreen-corner-size` |
| [`helium`](../mixins/helium/default.nix) | Helium, the default browser when it's there: a Chromium fork that plays DRM-protected streams (it fetches Widevine itself, after asking) | |
| [`firefox`](../mixins/firefox.nix) | Firefox, the default browser if there is no Helium (plays DRM-protected streams) | |
| [`qutebrowser`](../mixins/qutebrowser.nix) | qutebrowser with mpv, yt-dlp, GStreamer, spell checking | |
| [`apps`](../mixins/apps.nix) | KeePassXC | |
| [`discord`](../mixins/discord.nix) | Discord; in no profile, because it isn't free software | |
| [`discord-phoenix`](../mixins/discord-phoenix.nix) | Discord Phoenix, Discord's native (Rust) client, patched past its account gate, with the GStreamer plugins its video needs -- a second program next to `discord`'s Electron one ([nix-discord-phoenix-patched](https://github.com/Nishimara/nix-discord-phoenix-patched) + [DiscordPhoenixPatcher](https://github.com/Vendicated/DiscordPhoenixPatcher), pinned in [`pins.json`](../pins.json)) | `discord-phoenix-fhs`, `discord-phoenix-experiments` |
| [`dotfiles`](../mixins/dotfiles.nix) | the mechanism: each [`dotfiles/<program>`](../dotfiles) (helix, foot, mango, mako, instantmenu, zsh) linked into `~/.config` for you and (helix) root — from the generation, or from the clone itself for the ones in `dotfiles-live` (edit, no rebuild). The files in there are mine, so [`profiles.personal`](#function-and-taste) is what lists it | `dotfiles`, `dotfiles-live` |
| [`personal`](../mixins/personal.nix) | my defaults that aren't files: the zsh plugins — Helix's keys ([zsh-helix-mode](https://github.com/Multirious/zsh-helix-mode)), the greyed-out suggestion from history, the command that is red until it exists — and the ly login screen's look. **Taste, not function** — [below](#function-and-taste) | `ly-settings` |
| [`syncthing`](../mixins/syncthing.nix) | Syncthing, running as you from boot; set it up at <http://127.0.0.1:8384> | `username` |
| [`dev`](../mixins/dev.nix) | Helix with rust-analyzer, clangd and taplo; Rust (cargo, clippy, rustfmt), gcc, make, cmake, bear, gdb, lldb; Claude Code | |
| [`zsh`](../mixins/zsh.nix) | zsh as your login shell, with the `/etc` files it needs (`ZDOTDIR`, the login environment, completion and a history). The prompt and Helix's keys are taste: [`dotfiles/zsh/.zshrc`](../dotfiles/zsh/.zshrc) and `personal` | `zsh-login-shell` |
| [`art`](../mixins/art/default.nix) | Krita, GIMP, Blender, and Septabee from [septabee-nix](https://github.com/MaezrFulldive/septabee-nix) (pinned in [`pins.json`](../pins.json); it downloads upstream's build itself) | `septabee-variant` |
| [`fingerprint`](../mixins/fingerprint.nix) | fingerprint login at ly (empty password, Enter, touch): fprintd, polkit, the PAM setup; `fprintd-enroll` as you | `fingerprint-driver` (`"stock"` or `"validity"`) |
| [`sshd`](../mixins/sshd.nix) | sshd, key logins only, for pushing updates from another machine | |

The defaults of the settings several mixins share (`uid = 1000`,
`packages`, `session-commands`) are in [`lib/make-host.nix`](../lib/make-host.nix);
[every setting](mixins-reference.md#every-setting) lists all of them in one
table.

## Function and taste

This configuration is meant to be usable by someone who wants these
programs and none of my defaults, so the two are kept apart:

- **Function** is everything that makes a machine work: the boot, the
  network, the services, the desktop, and which programs are installed.
  `profiles.common`, `profiles.laptop`, `profiles.server` and every mixin
  they list are function only.
- **Taste** is how I like those programs set up: my configuration files, my
  prompt, my keybindings, my login screen. All of it is
  [`profiles.personal`](../profiles/personal.nix) -- the
  [`dotfiles`](../mixins/dotfiles.nix) mixin (which links
  [`dotfiles/`](../dotfiles) into `~/.config`) and
  [`personal`](../mixins/personal.nix) (the defaults that aren't files) --
  and my hosts list it **last**:

```nix
  mixins = profiles.laptop ++ (with mixins; [ dev zsh art ]) ++ profiles.personal;
```

Drop that one name from a host file and you have the same machine: it
builds, boots, logs in, plays sound and runs the same programs, each with
its own defaults instead of mine. Nothing in `mixins/` reaches into
`dotfiles/`, and nothing outside `profiles.personal` sets a preference.

The line runs through programs, not around them. zsh is function -- it's a
shell, you asked for it -- so `mixins/zsh.nix` installs it, makes it your
login shell and gives it the `/etc` files it needs to work at all
(completion, a history file, the login environment). The prompt in
`dotfiles/zsh/.zshrc` and Helix's keybindings from `mixins/personal.nix` are
taste, and a host without them gets a plain, working zsh.

## Order

Mixins are applied in the order of the list, and a later one can change
anything an earlier one set: there are no priorities like NixOS's
`mkForce`, the last one wins. `base` comes first (it sets up the package
sets everything else uses); machine-specific things go next, and
`profiles.personal` last of all, since taste is what should win over a
default somebody else chose.

A mixin can ask whether the host has another one: `desktop` makes Helium
the default browser when the host has the `helium` mixin, and `boot-uefi`
moves the rescue console to tty2 when it has `desktop`.

## Writing a mixin

A mixin is a function that takes one attrset, like a NixOS module, and
returns [infusions](sixos-for-nixos-users.md#infusions-instead-of-modules)
(an attrset, or a list of them) that change the host:

```nix
# mixins/gaming.nix
{ host, settings, desktop-pkgs, ... }:

{
  # programs: append them to `sw`, the system's package list
  sw.__input.paths.__append = with desktop-pkgs; [ mangohud gamemode ];

  # a service (sixos's own, or one of ours in modules/)
  targets.earlyoom.__assign = host.services.earlyoom { min-free-percent = 10; };

  # a kernel parameter
  boot.kernel.params.__append = [ "mitigations=off" ];
}
```

and list it, as `gaming`, in the hosts that want it. The arguments:

| argument | what it is |
| --- | --- |
| `settings` | the host's settings, with the shared defaults |
| `host` | the finished host (sixos's `host-final`): `host.services.<name>`, `host.targets.<name>`, `host.six.mkOneshot`, `host.users` ... |
| `pkgs` | the base system's nixpkgs (`host.pkgs`), as pinned by sixos: s6, busybox, doas, nix. Also for `writeScript` and the like. |
| `desktop-pkgs` | a current NixOS release (`pins.json`): the kernel and nearly every program, prebuilt |
| `has-mixin` | `has-mixin "desktop"`: whether the host lists that mixin |
| `name` | the host's name |
| `lib`, `infuse`, `sources` | nixpkgs' lib, [infuse](https://codeberg.org/amjoseph/infuse.nix), and every pinned source ([`lib/sources.nix`](../lib/sources.nix)) |

A setting of your own is just a name you read: `settings.gpu or "amd"`.
List the settings a mixin reads in a comment at its top.

## One machine only: inline mixins

Something for one machine needs no file: put the function (or a plain
infusion) right into its list.

```nix
  mixins = with mixins; [
    base
    ...
    desktop
    # this machine only
    ({ host, ... }: {
      targets.earlyoom.__assign = host.services.earlyoom { };
    })
    { boot.kernel.params.__append = [ "mem_sleep_default=deep" ]; }
  ];
```

Every function in the list is called as a mixin; every attrset that isn't
one of the named mixins is applied as an infusion as it is.

## Profiles

A profile is a list of mixins that several machines share, in
[`profiles/`](../profiles), and a host file gets them as `profiles`:

| profile | mixins | for |
| --- | --- | --- |
| [`common`](../profiles/common.nix) | `base boot-uefi network rescue-tools` | every machine: the generic default |
| [`server`](../profiles/server.nix) | `common` + `sshd` | machines without a screen |
| [`laptop`](../profiles/laptop.nix) | `common` + `sound desktop touchscreen qutebrowser apps syncthing fingerprint` (`firefox` is listed, commented out) | every laptop |
| [`personal`](../profiles/personal.nix) | `dotfiles personal` | my machines, and nobody else's: [below](#function-and-taste) |

Both laptops here have a touch panel and a fingerprint reader, so both of
those mixins are in the profile. What only one machine has goes after it, in
its host file: `slave1` adds `dev`, both add `art`. A *setting* can be for
one machine even when the mixin is shared -- `slave1` is the one that sets
`fingerprint-driver = "validity"`, because its X280 reader is the one stock
libfprint doesn't know.

A profile is a file that takes `{ mixins, profiles }` and returns a list
(lists inside the list are flattened), so one can build on another:

```nix
# profiles/laptop.nix
{ mixins, profiles }:

profiles.common ++ (with mixins; [ desktop firefox ])
```

## A machine written from scratch

If a host file evaluates to a function instead of `{ settings, mixins }`,
it is used as it is: a sixos host overlay `host-final: host-prev: ...`, with
none of the mixins. That's for a machine that shares nothing with these
(a router, a board that doesn't boot with GRUB).
