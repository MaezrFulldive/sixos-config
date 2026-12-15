# Configuring a machine

## Where things are

`/etc/sixos` is this machine's configuration, like NixOS's `/etc/nixos`. It
is a git clone of this repository, [sixos-config](https://github.com/MaezrFulldive/sixos-config),
the same on every machine:

| | what's in it |
| --- | --- |
| `hosts/slave1.nix` (say) | **this machine**: its settings (user name, disk driver, extra programs, session programs) and the mixins it is made of. The file name is the host name. |
| `mixins/` | the pieces machines are made of: `base`, `boot-uefi`, `network`, `rescue-tools`, `desktop`, `touchscreen`, `helium`, `firefox`, `qutebrowser`, `apps`, `discord`, `syncthing`, `dev`, `art`, `fingerprint`, `sshd` ([mixins.md](mixins.md)) |
| `profiles/` | lists of mixins machines share: `common`, `server`, `laptop` ([mixins.md](mixins.md#profiles)) |
| `modules/` | services of our own: NetworkManager, the D-Bus system bus, earlyoom ... ([services.md](services.md)) |
| `site/` | what sixos reads besides the hosts; `site/overlay.nix` changes every machine at once ([multiple-machines.md](multiple-machines.md)) |
| `pins.json` | which sixos and nixpkgs are used; moved weekly, after the VM test passes |
| `patches/sixos/` | the changes this setup makes to sixos |
| `default.nix`, `lib/` | puts it together, so `nix-build /etc/sixos -A hosts.slave1.configuration` builds the system |

It belongs to **you**, not to root, so editing it and every git command
there work as your user, with your own SSH key: `vim`, `git pull`,
`git commit`, `git push`, no `doas` in front of any of them. (Root can't
do that: `doas` clears the environment and sets `HOME=/root`, so `ssh`
there finds neither `~/.ssh/id_*` nor `$SSH_AUTH_SOCK`.) Changing the
*system* still takes root, and `sixos-rebuild` asks `doas` for that one
step itself.

The `sixos-config-owner` target (`mixins/base`) sets the ownership at every
boot, so a fresh install gets it too.

There is no channel and no `nixos-rebuild`. The system is whatever
`nix-build` builds from `/etc/sixos` (`sixos-rebuild` does that for you).

## Change something, then switch to it

```sh
vim /etc/sixos/hosts/slave1.nix
sixos-rebuild switch
```

`sixos-rebuild` builds the configuration of this machine (the host whose
name the machine has) from `/etc/sixos`, as your user, then asks `doas`
for the last step:

| | does | the same by hand |
| --- | --- | --- |
| `switch` | switch the running system (starting the services the configuration adds, stopping the ones it drops; see below for the ones it *changes*), and boot it from now on | `doas ./result/bin/deploy` |
| `boot` | boot it from the next boot on; the running system is untouched | `doas ./result/bin/nextboot` |
| `test` | switch the running system only; a reboot goes back | `doas ./result/bin/activate` |
| `dry-activate` | show which services would start, stop or restart | `doas ./result/bin/dry-activate` |
| `build` | only build it (prints its store path) | `nix-build /etc/sixos -A hosts.slave1.configuration` |

Two options work with all of them. `--update` first pulls the newest
commits ([Updating](#updating)). `--config DIR` builds from another clone
instead of `/etc/sixos`, say `~/sixos-config`, to try a change before
committing it.

`--host NAME` builds `hosts/NAME.nix` instead of the one named after the
machine. You need it when the two don't agree -- after renaming a host
file, say: `sixos-rebuild switch` then says there is no
`hosts/<old name>.nix` and lists the host files there are. Switch once with
`--host <new name>`; the machine takes that name at the next boot (the
`set-hostname` service), and plain `sixos-rebuild switch` finds it again.

**A service whose configuration changed keeps running with the old one.**
`s6-rc-update` restarts a service only if it disappeared, changed type
(oneshot/longrun), or depends on something that did -- a new `run` script is
not one of its triggers. The live definition *is* swapped, so the next start
uses it, but the running process does not. Restart it yourself:

```sh
doas s6-svc -r /run/service/fprintd       # a longrun
doas s6-rc -d change NAME && doas s6-rc -u change NAME   # a oneshot
```

That is what left the dbus-daemon on an old configuration, and with it the
fprintd and polkitd restart loop further down. It also means your mango
session survives a `switch` that changes ly: the new ly only takes effect at
the next boot.

**The oneshots that make links are the exception.** They are the ones whose
work is *outside* the store — `dotfiles` (the links in `~/.config`),
`etc-ssl` (`/etc/ssl`, `/etc/nix`, `/etc/gitconfig`, `/etc/nsswitch.conf`)
and `zsh-etc` (`/etc/zshenv`, `/etc/zprofile`, `/etc/zshrc`) — so leaving
them alone meant a new dotfile or a new `/etc` link silently waited for the
next boot. Each is marked `etc/redo-on-switch/<name>` in the generation, and
`sixos-rebuild switch` (and `test`) brings those down and up again after
activating, in the same `doas` call as the activation itself. They are
written to be safe to repeat; nothing depends on them, so nothing else is
stopped with them.

If a change breaks booting, pick **"sixos (fallback)"** in GRUB: it is the
system you booted before the last `switch`/`boot`.

If `switch` would restart ly (most changes to ly or its settings do), your
mango session ends. Use `boot` and reboot instead if you have work open.

### Keeping your changes

Commit them, and push them, so your other machines and the next reinstall
get them:

```sh
cd /etc/sixos
git diff
git commit -am "slave1: add thunderbird"
git push
```

Or work in a clone of your own and let `/etc/sixos` pull from GitHub:

```sh
git clone git@github.com:MaezrFulldive/sixos-config ~/sixos-config
cd ~/sixos-config && vim hosts/slave1.nix
sixos-rebuild build --config ~/sixos-config     # try it
git commit -am "slave1: add thunderbird" && git push
sixos-rebuild switch --update                   # /etc/sixos pulls it, then switches
```

## Programs

Add them to `packages` in the host's settings:

```nix
  settings = {
    ...
    packages = pkgs: with pkgs; [ helix thunderbird mpv ];
  };
```

`pkgs` is a current NixOS release (`nixos-26.05`). Search names on
<https://search.nixos.org/packages>. Programs end up in
`/run/current-system/sw/bin`, on everyone's `PATH`, as soon as
`sixos-rebuild switch` finishes, and in the launcher if they have a
`.desktop` file. **The command isn't always the package's name**: helix is
`hx`, ripgrep is `rg`. To see what a package installed:
`ls $(nix-build /etc/sixos -A sources.desktop-pkgs.helix --no-out-link)/bin`.
Terminal programs (helix, htop) open in foot when started from the launcher
(their `.desktop` file says `Terminal=true`); a program with no `.desktop`
file at all is what `sixos-run` is for.

Programs several machines want go in a mixin of their own
([mixins.md](mixins.md#writing-a-mixin)).

`nix-shell -p something` works too, for trying a program without installing
it. It uses this same nixpkgs only if you pass it:
`nix-shell -I nixpkgs=$(nix-instantiate --eval -E '(import /etc/sixos { }).sources.nixpkgs-desktop-path' | tr -d '"') -p mpv`.

**Unfree programs** (Steam, Discord ...) are refused until you allow them.
Take them from a copy of the same nixpkgs that allows them:

```nix
    packages = pkgs:
      let unfree = import pkgs.path { localSystem = "x86_64-linux"; config.allowUnfree = true; };
      in [ unfree.discord ];
```

There is no home-manager. Your dotfiles are ordinary files in your home
directory — the [`dotfiles`](mixins-reference.md#dotfiles) mixin links the
ones kept in [`dotfiles/`](../dotfiles) into `~/.config`, and they, like
every other preference here, come with `profiles.personal`
([function and taste](mixins.md#function-and-taste)).

Most of them change with a `sixos-rebuild switch`, like everything else. The
ones in `dotfiles-live` (on `slave1`: `zsh`) don't — `~/.config/zsh` is a
link to `/etc/sixos/dotfiles/zsh`, so

```sh
hx ~/.config/zsh/.zshrc                  # the file in the clone, no doas
source ~/.config/zsh/.zshrc              # this shell; new ones read it anyway
git -C /etc/sixos commit -am "zsh: an alias"
```

is the whole loop: no rebuild, and git is the history. The trade is that a
live file is outside the system, so a rollback does not take it back
([the mixin](mixins-reference.md#dotfiles)).

## The desktop

The `desktop` mixin gives ly and mango, set up with the programs mango's
defaults are made for ([`mixins/desktop/session.nix`](../mixins/desktop/session.nix)):

| | | |
| --- | --- | --- |
| terminal | foot | `Alt+Return` |
| launcher | `sixos-launcher` (instantmenu) | `Alt+Space` |
| the whole menu | `sixos-menu`: the launcher, emoji, passwords, windows, layouts, the session ([`mixins/desktop/menu`](../mixins/desktop/menu/default.nix)) | `Super+A` |
| screenshots | grim + slurp + wayfreeze, annotated in satty | `Print` (an area), `Shift+Print` (all, to the clipboard) |
| clipboard | wl-clipboard (`wl-copy`, `wl-paste`), wl-clip-persist, cliphist | `Super+V`: history |
| locking and idling | swaylock, started by `sixos-lock` or after `menu-idle` minutes by swayidle | `Super+Shift+X`, `Super+X`: the session menu |
| sound | PipeWire, WirePlumber, pipewire-pulse; the cards come from the [`sound`](../mixins/sound.nix) mixin | volume keys; `wpctl status` |
| portals | xdg-desktop-portal with two backends: wlr (screenshots, screen sharing — click a screen to pick it) and termfilechooser (the open/save dialog, answered by nnn). No gtk backend, so programs don't get a system light/dark preference ([below](#the-portals-and-the-file-picker)) | |
| file manager | nnn, in foot. `xdg-open DIR`, "show in folder" and the menu's `sixos-open` all land there, and it is the open/save dialog too | |
| passwords for programs | KeePassXC, through the Secret Service (`org.freedesktop.secrets`): a program's own passwords go into your database, not a second keyring ([below](#keepassxc-as-the-keyring)) | `Super+Shift+K`: its window |
| brightness | brightnessctl | brightness keys |
| key and mouse events | wev | |

The `helium` mixin adds Helium, the default browser. It is a Chromium fork
with the Google services taken out, and it plays DRM-protected streams
(Netflix, Spotify, Disney+ ...): the first site that needs DRM asks to
allow protected content, and Helium then downloads Google's Widevine module
by itself -- refuse and nothing is downloaded. Afterwards the switch is in
`helium://settings/content/protectedContent`, which also deletes the module
again.

The `firefox` mixin adds Firefox (the default browser if there is no
Helium). It plays DRM-protected streams the same way: the first site that
needs DRM shows a bar asking to enable it, and Firefox then downloads
Google's Widevine module by itself.

The `qutebrowser` mixin adds qutebrowser (the default browser if there is
neither), mpv and yt-dlp (videos), GStreamer and its plugins, hunspell
dictionaries (in qutebrowser: `:set spellcheck.languages '["en-US"]'`),
pdf.js (PDFs open in qutebrowser) and `certutil`. qutebrowser can't play
DRM-protected streams; YouTube and the like work.

mango reads `~/.config/mango/config.conf`, or `/etc/mango/config.conf` if you
don't have one. To customize it:

```sh
mkdir -p ~/.config/mango && cp /etc/mango/config.conf ~/.config/mango/
```

The copy ends with `source=/etc/mango/sixos.conf`: keep that line, it adds
the bindings and the clipboard programs above (and keeps them up to date).

Programs that should run for as long as you're logged in (a notification
daemon, a status bar) go in the `session-commands` setting; sound is always
started. See [services.md](services.md#programs-that-run-with-your-session).

Without the `desktop` mixin, the machine boots to a text login on tty1,
with the network and the rescue tools.

### The portals and the file picker

A program that wants to take a screenshot, share a screen or show you a file
dialog asks `xdg-desktop-portal`, which hands the job to a backend. Here:

- **screen sharing** asks what to share: **click the window or the screen you
  want.** You get an instantmenu with `Click a window ...` and
  `Click a screen ...` at the top, then every source as a line you can pick
  with the keyboard instead. Clicking a window works because mango's IPC knows
  where each window is, which the Wayland protocols alone do not say; a window
  on another tag isn't on screen to click, so pick it from the list. Windows
  are offered even when the program asked only for a screen — which is what
  Discord does. Escape shares nothing.
- **screenshots and colour picking** go to `xdg-desktop-portal-wlr` as well,
  which does both by clicking, built in.
- **the open/save dialog** goes to `xdg-desktop-portal-termfilechooser`, which
  opens **nnn** in a foot window. Pick a file and quit; the program that asked
  gets what you chose. Saving hands nnn a destination file with instructions in
  it — navigate to where you want it and pick it. Every toolkit uses it:
  `GTK_USE_PORTAL=1` covers GTK *and* Chromium and Electron (they ask GTK for
  the dialog), and `QT_QPA_PLATFORMTHEME=xdgdesktopportal` covers Qt.
- **folders** open in nnn too: `xdg-open .`, a browser's "show in folder", and
  the menu's `sixos-open` all go through `sixos-files.desktop`, which runs
  `foot nnn`.
- **light or dark** comes from `xdg-desktop-portal-luminous`, which also
  answers the "allow this?" dialogs and `RemoteDesktop` (injected input).

There is deliberately **no gtk backend** — luminous and termfilechooser cover
what it used to do. To change light to dark and back, edit one line in
`~/.config/xdg-desktop-portal-luminous/config.toml`:

```toml
color_scheme = "dark"   # "light", or "default" for no preference
```

It is re-read the moment you save it — no rebuild, no logging out. **Only
those three values**: luminous panics on anything else and takes the
light/dark answer down with it. The GTK theme, icons, cursor and UI font are
separate, in `sw/etc/xdg/gtk-{3.0,4.0}/settings.ini`; your own
`~/.config/gtk-3.0/settings.ini` wins over those.

**Your home folders** — `Documents`, `Downloads`, `Pictures`, `Projects` and
the rest — are made at login by `xdg-user-dirs-update`, which also writes
`~/.config/user-dirs.dirs` so file dialogs and `xdg-user-dir PROJECTS` know
where they are. It only ever adds, so one you move or delete stays as you left
it. (`Projects` is not in the freedesktop set; nixpkgs' xdg-user-dirs carries
it anyway.)

To use a different file manager, point `cmd` in
`~/.config/xdg-desktop-portal-termfilechooser/config` at one of the other
wrappers the package ships (`yazi-wrapper.sh`, `lf-wrapper.sh`,
`ranger-wrapper.sh`, `vifm-wrapper.sh`, `superfile-wrapper.sh`) — your own
config wins over the one in `/etc/xdg`. Set `env=TERMCMD=foot` there too.

### KeePassXC as the keyring

KeePassXC is both the password manager you open yourself (`Super+K` copies an
entry's password, `Super+Shift+K` raises its window) and the machine's
*keyring*: the `org.freedesktop.secrets` service that programs use to store
passwords of their own. One database, one master password, synced between
machines like any other file -- rather than a second gnome-keyring with a
second password that only programs ever look in.

It starts with your session and the settings it needs are put into
`~/.config/keepassxc/keepassxc.ini` for you. **One step is yours**, and
nothing works without it:

1. Make the database, once: open KeePassXC (`Super+Shift+K`), *Create new
   database*, and save it where
   [`menu-keepassxc-database`](mixins-reference.md#every-setting) says --
   `~/sync/Passwords.kdbx` on `slave1`. Pick a master password you can type.
2. Database Settings -> **Secret Service Integration** -> tick *Expose
   entries under this group* and choose a group (making one called
   `Secrets`, apart from your own entries, keeps programs' clutter out of the
   way).

Until step 2 is done every request is answered with an empty list and no
error: a program that wants to save a password quietly has nowhere to put
one. `busctl --user list | grep secrets` shows the name is claimed;
`secret-tool store --label=test foo bar` then `secret-tool lookup foo bar`
shows the whole path works.

It asks **once**, for the master password, and not again until the screen
locks: the per-program "allow access?" dialog is off (its Remember button only
lasts as long as that program's D-Bus connection, so a restarted program asked
again every time), the 15-minute idle re-lock is off, and `sixos-lock` locks
the database instead — same key, same idle timeout as everything else.

**If programs stop being able to save passwords**, look at
`FdoSecrets/Enabled` in `~/.config/keepassxc/keepassxc.ini`. KeePassXC sets it
to `false` itself when it cannot claim the bus name -- which happens if a
second KeePassXC starts while one is already running -- and says nothing
about it. Logging out and in puts it back
([mixins-reference.md](mixins-reference.md#the-keyring)).

**KeeShare** shares a group between databases -- your own two machines, or
someone else you trade a few entries with. The share is a file; put it in a
Syncthing folder (`~/sync/keeshare/`) and both ends see it. Your signing key
was generated on first run and lives in `keepassxc.ini`; the other end has to
trust it the first time it sees a share you signed. Right-click a group ->
*Sharing* to export or import one.

### SSH keys

Logging in through ly starts one `ssh-agent` for the session, on
`/run/user/<uid>/ssh-agent`, and puts the keys in `~/.ssh/` that have no
passphrase into it. `$SSH_AUTH_SOCK` points at it in every terminal and in
everything started from the session, so `ssh`, `git` and `scp` just work,
and there is no `eval "$(ssh-agent -s)"` to repeat (each of those left
another agent running).

A key with a passphrase is left out, because nothing can ask for it at
login; add it once per session with `ssh-add ~/.ssh/<key>`. `ssh-add -l`
lists what the agent holds.

## Services

Services are started at boot by s6-rc. Every long-running service has a log
in `/var/log/<name>/current`.

| task | command |
| --- | --- |
| list running services | `doas s6-rc -a list` |
| list all services | `doas s6-rc-db list all` |
| start a service (and what it needs) | `doas s6-rc -u change NAME` |
| stop it (and what needs it) | `doas s6-rc -d change NAME` |
| restart a long-running one | `doas s6-svc -r /run/service/NAME` |
| is it running, since when | `doas s6-svstat /run/service/NAME` |
| read its log, with readable times | `s6-tai64nlocal < /var/log/NAME/current` |
| follow its log | `tail -f /var/log/NAME/current` |

A service that crashes is restarted automatically (about once a second). A
service that *fails to start* is reported once and left alone; s6-rc has no
"failed" state to look at later, so check the log.

If a service on the D-Bus system bus restart-loops with **"Failed to get
name"** or **"Lost the name"** (fprintd, polkitd), the *running* bus is
missing its policy. A program may only own its bus name if a file from its
own `share/dbus-1/system.d` is loaded, and the bus reads those once, at
startup. Adding the service puts the file in the new bus configuration, but
the bus already running is still on the old one, so the name is denied and
s6 keeps restarting the loser -- thousands of times an hour, which buries
every other message in its log. Restart the bus, or reboot:

```sh
doas s6-svc -r /run/service/dbus     # NetworkManager reconnects by itself
```

To add services, see [services.md](services.md).

## Users and passwords

Users are defined in the configuration (yours by the `username` setting),
the password hashes live only in `/etc/shadow`. To change a password:

```sh
HASH=$(mkpasswd -m sha512)                            # asks for the new password
doas sed -i "s|^me:[^:]*:|me:$HASH:|" /etc/shadow     # `root` instead of `me` for root
```

New users go in an inline mixin (`/etc/passwd` is generated from the
configuration), then get a line in `/etc/shadow`:

```nix
    ({ pkgs, ... }: {
      users.alice.__assign = {
        uid = 1001;
        hashed-password = "x";        # "x": the hash is in /etc/shadow
        home-directory = "/home/alice";
        shell = "${pkgs.bashInteractive}/bin/bash";
        groups = [ "_video" "_input" "_audio" ];
      };
    })
```

and their home directory: `doas mkdir -m 700 /home/alice && doas chown 1001:1001 /home/alice`.

## Network and Wi-Fi

NetworkManager handles Wi-Fi and wired networks:

```sh
nmtui                         # a menu: connect, edit networks
nmcli device wifi list        # networks in range
nmcli device wifi connect "My Network" --ask
```

No `doas` needed. The networks you connect to are saved in
`/etc/NetworkManager/system-connections/` and survive updates and
reinstalls that reuse the disk. Wired networks are configured by DHCP as
soon as a cable is plugged in.

Settings for NetworkManager itself: the `networkmanager-settings` setting
(e.g. `{ main.dns = "none"; }`, `{ device."wifi.scan-rand-mac-address" = "no"; }`),
or files in `/etc/NetworkManager/conf.d/`, which need no rebuild
(`doas s6-svc -r /run/service/networkmanager` after a change).

## Tools for when something is broken

The `rescue-tools` mixin installs enough to repair the system from its own
console without a second computer: `vim`, `nano`, `git`, `curl`, `wget`,
`ssh`/`scp`, `rsync`, `w3m` (a text web browser, e.g. for a captive
portal), `nmtui`/`nmcli`/`iw`, `htop`, `tmux`, `lsblk`, `parted`, `gdisk`,
`mkfs.ext4`/`mkfs.fat`, `efibootmgr`, `lspci`, `lsusb`, `file`, `tree`,
`jq`, `rg`, `ncdu`, `lsof`, `unzip`, `xz`, `zstd`.

The console login on tty2 (tty1 without the desktop) works even when ly or
mango don't. If the last update broke something, pick
**"sixos (fallback)"** in GRUB.

## Files in /etc

`/etc/passwd`, `/etc/group`, `/etc/hosts`, `/etc/doas.conf` and
`/etc/profile` are links into `/run/current-system/etc/`, so they follow each
`switch`. So are `/etc/pam.d`, `/etc/ssl`, `/etc/nix`, `/etc/gitconfig`,
`/etc/xdg`, `/etc/mango` and `/etc/fonts`. The rest of `/etc` is ordinary
files you may edit.

To have the configuration manage another file, add it to
`extra-configuration-links` in a mixin:

```nix
    ({ pkgs, ... }: {
      extra-configuration-links."etc/foo.conf".__assign =
        pkgs.writeText "foo.conf" "...";
    })
```

It then appears in `/run/current-system/etc/`. Link it into `/etc` once
yourself (`doas ln -s /run/current-system/etc/foo.conf /etc/foo.conf`);
after that it follows every `switch`.

## Updating

```sh
sixos-rebuild switch --update
```

`--update` runs `git pull --ff-only` in `/etc/sixos` before building: you
get the newest sixos and nixpkgs, and whatever you pushed from your other
machines. `main` gets new pins only when the VM test passed with them. It
prints the commits it pulled, and how to go back (`git -C /etc/sixos reset
--hard <old commit>`, then `sixos-rebuild switch`), or pick
"sixos (fallback)" in GRUB.

If you committed in `/etc/sixos` and didn't push, the pull can't
fast-forward; merge yourself (`cd /etc/sixos && git pull`).

If an update renames or drops a setting or a mixin, the build stops with
an error naming it, and nothing is switched.

To free disk space: `doas nix-collect-garbage`. It never removes the
current or the fallback system.

### When a build dies on `/setup: No such file or directory`

```
source-stdenv.sh: line 2: /setup: No such file or directory
```

The `nix-daemon` -- which does the building for every `nix-build` you run
as yourself -- is older than the nixpkgs it is being asked to build.
Today's nixpkgs builds every package with `__structuredAttrs`: the build
reads its variables from a file whose name Nix passes in
`$NIX_ATTRS_SH_FILE`. Nix 2.3, which sixos's `nix-daemon` service runs
unless it is given a package, never sets it, so `$stdenv` is empty and the
build dies on its first line. Which Nix is running:

```sh
ps aux | grep '[n]ix-daemon --option'
```

`base` gives the daemon a current Nix, so a machine that has switched to
this configuration doesn't have this problem. One that hasn't yet does,
and it can't switch its way out: the old daemon has to build the system
that replaces it. Build that system as **root** instead -- root works on
the store directly and doesn't go through the daemon:

```sh
# the Nix this configuration installs.  Only downloaded, not built, so the
# old daemon manages it
new_nix=$(nix-build /etc/sixos -A sources.desktop-pkgs.nix --no-out-link)

# build this machine with it, as root
system=$(doas "$new_nix/bin/nix-build" /etc/sixos \
  -A "hosts.$(cat /proc/sys/kernel/hostname).configuration" --no-out-link)

doas "$system/bin/nextboot"   # boot it from the next boot on
doas reboot
```

Only this once. `sixos-rebuild switch` works from then on, because the
system it just booted runs the new daemon.

## Coming from an older install

Installs from before this repository existed have an `/etc/sixos` with only
`hosts/<host>.nix`, `default.nix` and `sixos-laptop.json` (or a whole copy
of sixos-laptop). To change over:

```sh
doas mv /etc/sixos /etc/sixos.old
git clone git@github.com:MaezrFulldive/sixos-config /tmp/sixos-config
doas mv /tmp/sixos-config /etc/sixos
```

(Clone it as yourself, so it is yours and `git push` works; the
`sixos-config-owner` target takes care of that from the first boot on.)

Then make `/etc/sixos/hosts/<host>.nix` match the old one
(`/etc/sixos.old/hosts/<host>.nix`, or `site/hosts/` in a whole copy):

| old setting | now |
| --- | --- |
| `args@{ laptop-host, ... }: laptop-host args { ... }` | `{ mixins, ... }: { settings = { ... }; mixins = with mixins; [ ... ]; }` |
| `username`, `uid`, `root-disk-modules`, `session-commands`, `ly-settings`, `networkmanager-settings` | the same, in `settings` |
| `extra-packages` | `packages`, in `settings` |
| `desktop = true` | the `desktop` mixin |
| `firefox` (on with the desktop) | the `firefox` mixin |
| `qutebrowser = true` | the `qutebrowser` mixin |
| `sshd = true` | the `sshd` mixin |
| `console`, `kernel-params` | `console` in `settings`; kernel parameters in an inline mixin |
| `extra-config = host: { ... }` | an inline mixin at the end: `({ host, ... }: { ... })` |

and switch, with the `sixos-rebuild` you have (it builds the new
`/etc/sixos` as it is):

```sh
sixos-rebuild switch
```

Once that works, `doas rm -r /etc/sixos.old`.
