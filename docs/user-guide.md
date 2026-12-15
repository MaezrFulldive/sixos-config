# User guide

For someone installing this for the first time: from an empty laptop to a
desktop you can use and change. You don't need to know NixOS. The other
[docs](README.md) go deeper; this page links to them where it matters.

**What you get:** a Linux system built with Nix, like NixOS, but started and
supervised by [s6](https://skarnet.org/software/s6/) instead of systemd
([sixos](https://codeberg.org/amjoseph/sixos)). The desktop is the mango
Wayland compositor, with ly as the login screen. The whole system is
described by files in `/etc/sixos`, so you can read it, change it, and
rebuild it on another machine.

## Before you decide

- **It replaces everything on the disk.** There is no dual boot.
- **The disk is not encrypted.** Don't use this on a laptop whose loss would
  expose something that matters.
- **UEFI, x86-64, Secure Boot off.** It is made for two ThinkPads (X280 and
  Yoga 260). Other laptops may need work.
- **No Bluetooth** is set up.
- **The clock shows Arizona time (UTC-7).** sixos has that built in, and
  there is no setting for it yet. The clock itself is right; only the
  displayed time is off.
- **The keyboard is US** at the login screen and the console. On the desktop
  you can change it ([below](#make-it-yours)).
- **It is one person's configuration, shared.** There is no support team and
  no promise of stability.

## 1. Make your own copy

Your machine is described by a file in this repository, and you will want to
save changes to it, so work in a fork.

1. Fork [sixos-config](https://github.com/MaezrFulldive/sixos-config) on
   GitHub.
2. In your fork, add `hosts/mylaptop.nix`. The file name becomes the
   machine's name: lowercase letters, digits and `-`.

```nix
{ mixins, profiles, ... }:

{
  settings = {
    username = "me";
    root-disk-modules = [ "nvme" ];   # a SATA disk: [ "ahci" "sd_mod" ]
    packages = pkgs: with pkgs; [ thunderbird ];   # any programs you want
  };

  mixins = profiles.laptop ++ (with mixins; [
    firefox
  ]);
}
```

`profiles.laptop` is the desktop, sound, the on-screen keyboard, fingerprint
login, qutebrowser, KeePassXC, Discord and Syncthing. Add names from
[the list of mixins](mixins.md#the-mixins) for more, such as `dev` or `art`.
The hosts already in the repository are the author's; end the list with
`++ profiles.personal` only if you want the author's keys and colours too.

Write this file before installing. The installer can make one for you, but
the one it writes leaves out the `sound` mixin, so you would have no sound
until you added it.

## 2. Install

1. Write a [NixOS ISO](https://nixos.org/download/) to a USB stick, turn off
   Secure Boot, boot from the stick and connect to the internet.
2. In a terminal, with your GitHub name in place of `YOU`:

```sh
nix-shell -p git
git clone https://github.com/MaezrFulldive/sixos-laptop.git
git clone https://github.com/YOU/sixos-config.git
cd sixos-laptop
sudo ./scripts/install-on-live-usb
```

3. Answer `mylaptop` to the host name question, and **yes** to using the
   existing host file.
   - If it says the file lacks disk drivers, press Ctrl+C, add the names it
     gives to `root-disk-modules`, and start again.
4. Check the summary. **Typing `erase` is the point of no return**: nothing
   on the disk is changed before it.
5. Choose your password and root's, wait, then `reboot` and remove the stick.

If it stops halfway, run it again and say yes to reusing the disk: what it
already downloaded is kept. More detail and fixes for boot problems are in
the [installer's README](https://github.com/MaezrFulldive/sixos-laptop#readme).

## 3. The first ten minutes

Log in on the login screen: your name is already chosen, so type your
password. You arrive at an empty desktop.

| press | to |
| --- | --- |
| `Alt+Space` | start a program |
| `Super+A` | open the menu with everything else in it |
| `Alt+Return` | open a terminal |
| `Super+X` | lock, log out, suspend, reboot or power off |

In a terminal:

```sh
nmtui                # connect to Wi-Fi
wpctl status         # your sound devices should be listed
fprintd-enroll       # if you have a fingerprint reader
```

After enrolling, log in or unlock with a finger: leave the password empty,
press Enter, touch the reader. Not every reader is supported
([which, and what to try](mixins-reference.md#fingerprint)).

## 4. Keys

These are the defaults. With `profiles.personal` many are different.

**Windows and workspaces**

| keys | |
| --- | --- |
| `Alt+Q` | close the window |
| `Alt+arrows` | move focus |
| `Super+Shift+arrows` | swap windows |
| `Alt+F` / `Alt+A` | fullscreen / maximize |
| `Alt+\` | float or tile the window |
| `Super+drag`, left / right button | move / resize |
| `Alt+Tab` | jump between windows |
| `Super+N` | next layout |
| `Ctrl+1` ... `Ctrl+9` | go to a workspace |
| `Alt+1` ... `Alt+9` | send the window to a workspace |
| `Super+Left`, `Super+Right` | previous, next workspace |
| `Super+M` | quit the desktop, **without asking** |

`Ctrl+1` to `Ctrl+9` are taken from browsers, where they usually switch tabs.

**Everything else**

| keys | |
| --- | --- |
| `Super+V` | clipboard history |
| `Super+E` | emoji |
| `Super+W` | find a window |
| `Super+K` | copy a password from KeePassXC |
| `Super+B` | power profile |
| `Super+F2` / `F3` / `F4` | brightness / volume / screen tint |
| `Print` | screenshot of an area, to annotate |
| `Shift+Print` | the whole screen, to the clipboard |
| `Super+Shift+X` | lock now (it also locks after 10 minutes) |

**Touch and touchpad**

| gesture | |
| --- | --- |
| four fingers left or right, on the touchpad | next or previous workspace |
| four fingers up | overview |
| swipe in from the right or left edge of the screen | next or previous workspace |
| swipe in from the bottom edge | overview |

Opening and saving files happens in **nnn**, a file manager in a terminal:
arrows to move, Enter to pick, `q` to quit. File dialogs in other programs
open it too.

## 5. Change the system

The loop is: edit a file, rebuild.

```sh
vim /etc/sixos/hosts/mylaptop.nix     # for example, add a program to packages
sixos-rebuild switch
```

Find names on <https://search.nixos.org/packages>. Run `sixos-rebuild` as
yourself; it asks for your password when it needs root.

| command | |
| --- | --- |
| `sixos-rebuild build` | only check that it builds |
| `sixos-rebuild test` | use it until the next reboot |
| `sixos-rebuild switch` | use it now and from now on |
| `sixos-rebuild boot` | use it from the next boot on |

To try a program without installing it: `nix-shell -p cowsay`.

Once a change works, save it in your fork. GitHub needs an SSH key for this
([Keeping your changes](configuring.md#keeping-your-changes)):

```sh
cd /etc/sixos
git remote set-url origin git@github.com:YOU/sixos-config.git   # once
git add -A && git commit -m "mylaptop: add thunderbird" && git push
```

## 6. Update, and go back

Updates come from the original repository, whose versions of sixos and
nixpkgs move only when an automatic install test passes with them:

```sh
cd /etc/sixos
git remote add upstream https://github.com/MaezrFulldive/sixos-config.git   # once
git pull --no-rebase upstream main
sixos-rebuild switch
```

You are running that repository's code as root, so read what you pull if
that matters to you: `git log -p ORIG_HEAD..` shows it.

**If an update breaks something**

- It still boots: undo the pull, then switch back. This also throws away
  changes you haven't committed:
  `git -C /etc/sixos reset --hard ORIG_HEAD && sixos-rebuild switch`
- It doesn't boot: choose **"sixos (fallback)"** in the boot menu, which is
  the system you booted before. The menu shows for three seconds.

There are only these two systems to choose from at boot, not a list of every
earlier one as on NixOS. To free disk space: `doas nix-collect-garbage`.

## Make it yours

Your own desktop settings go in a copy of mango's configuration:

```sh
mkdir -p ~/.config/mango
cp /etc/mango/config.conf ~/.config/mango/
chmod u+w ~/.config/mango/config.conf
```

Keep its last line, `source=/etc/mango/sixos.conf`: the menu, the clipboard
history and the screenshot and volume keys come from there. `Super+R` reloads
the file. Two common changes:

```
xkb_rules_layout=de
monitorrule=name:^eDP-,scale:1.5
```

Other settings, such as when the screen locks, are in the host file
([every setting](mixins-reference.md#every-setting)).

## When something is wrong

| problem | try |
| --- | --- |
| no sound, only "Dummy Output" in `wpctl status` | the host file needs the `sound` mixin (it is in `profiles.laptop`) |
| a sound card plugged in now isn't there | log out and in again |
| the desktop doesn't start | `Ctrl+Alt+F2` is a text console; log in as root there and read `/home/me/ly-session.log` |
| a service misbehaves | `doas s6-rc -a list` shows what runs; its log is `/var/log/NAME/current` |
| restart a service | `doas s6-svc -r /run/service/NAME` |
| a changed service still acts the old way | restart it: a rebuild doesn't |
| you want to change your password | [Users and passwords](configuring.md#users-and-passwords): `passwd` is not how it works here |
| you know the systemd command | [What systemd would have provided](services.md#what-systemd-would-have-provided) |

When reporting a problem, include the laptop's model, the output of
`git -C /etc/sixos log -1`, your host file, and the log of what failed. Read
the log first and remove anything private.
