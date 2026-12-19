# User guide

From an empty laptop to a desktop you can use and change. You don't need to
know NixOS.

## Before you decide

- **It replaces everything on the disk.** There is no dual boot.
- **The disk is not encrypted.** Don't use this on a laptop whose loss would
  expose something that matters.
- **UEFI, x86-64, Secure Boot off.** It is made for two ThinkPads (X280 and
  Yoga 260). Other laptops may need work.
- **No Bluetooth** is set up.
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
    timezone = "Europe/Berlin";       # without this, the clock is in UTC
    keyboard-layout = "de";           # without this, a US keyboard
    root-disk-modules = [ "nvme" ];   # a SATA disk: [ "ahci" "sd_mod" ]
    packages = pkgs: with pkgs; [ thunderbird ];   # any programs you want
  };

  mixins = profiles.laptop ++ (with mixins; [
    (package "firefox")
  ]);
}
```

`profiles.laptop` is the desktop, sound, the on-screen keyboard, fingerprint
login, qutebrowser, KeePassXC and Syncthing. Add names from
[the list of mixins](configuring.md#mixins) for more, such as `dev`, `art` or `(package "discord")`.
The hosts already in the repository are the author's; end the list with
`++ profiles.personal` only if you want the author's keys and colours too.

The installer can also write this file for you from your answers. Writing it
yourself is for choosing more than it asks about.

## 2. Install

1. Download the installer image from
   [sixos-laptop's releases](https://github.com/MaezrFulldive/sixos-laptop/releases)
   and write it to a USB stick. Everything on the stick is erased, so check
   its name with `lsblk` first:
   `sudo dd if=sixos-installer-x86_64-linux.iso of=/dev/sdX bs=4M status=progress oflag=sync`
2. Turn off Secure Boot and boot from the stick. The installer starts by
   itself. It asks for your keyboard, and for a Wi-Fi network if there is no
   cable.
3. For the configuration, give your fork's address:
   `https://github.com/YOU/sixos-config`. For the host name, answer
   `mylaptop`, and **yes** to using the existing host file if you wrote one.
   - If it says the file lacks disk drivers, press Ctrl+C, add the names it
     gives to `root-disk-modules` in `~/sixos-config/hosts/mylaptop.nix`, and
     run `sixos-setup` again.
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
press Enter, touch the reader. Not every reader is supported: see
`fingerprint-driver` in [the settings](configuring.md#settings).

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
| hold the top-left corner, drag with another finger | move a window |
| hold the top-left corner, tap two / three fingers | copy / paste |
| tap the top-left corner | draw a shape to run a command (teach it first: `sixos-hexecute-learn`) |

Opening and saving files happens in **nnn**, a file manager in a terminal:
arrows to move, Enter to open or pick, `q` to quit, `?` for all the keys. File
dialogs in other programs open it too.

| key | |
| --- | --- |
| `;` then `p` | show the file you're on in a window beside it, pictures and videos too |
| `P` | a smaller preview, inside nnn |
| `;` then `o`, `c` or `f` | find a file and open it, find one and go there, or list what matches |
| `Space`, then `p` or `v` | select files, then copy or move them here |
| `Enter` on an archive | look inside, extract or mount it |
| `c` | open a folder on another computer (ssh) or in cloud storage (rclone) |
| `u` | unmount it again |

To change its keys and bookmarks, add them to `settings` in your host file:

```nix
nnn-settings = {
  bookmarks = { d = "~/Documents"; w = "~/work"; };    # b, then d or w
  trash = true;                                        # delete to the trash
};
```

The rest are at the top of
[`mixins/desktop/nnn-config.nix`](../mixins/desktop/nnn-config.nix). With `profiles.personal` you get
mine, from [`mixins/personal`](../mixins/personal/default.nix).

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

Once a change works, save it in your fork. GitHub needs an SSH key for this:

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
the file. For example, to change the size of everything on a laptop's screen:

```
monitorrule=name:^eDP-,scale:1.5
```

Other settings, such as the keyboard, the timezone and when the screen
locks, are in the host file
([all of them](configuring.md#settings)).

### Light or dark

Change `color_scheme` to `"light"` or `"dark"` in
`~/.config/xdg-desktop-portal-luminous/config.toml`. It applies as soon as you
save. With the `personal` mixin that lasts until you log in again; to keep it,
change `dark-mode` in `mixins/personal/variables.nix`.

### Let programs save passwords

KeePassXC keeps your passwords and those that programs save, such as
Discord's login. Set it up once:

1. `Super+Shift+K` opens it. Create a database in your home directory.
2. In Database Settings, under Secret Service Integration, choose *Expose
   entries under this group* and pick a group.

It asks for your master password once, and locks together with the screen.

### Change your password

```sh
HASH=$(mkpasswd -m sha512)
doas sed -i "s|^me:[^:]*:|me:$HASH:|" /etc/shadow
```

Use your user name instead of `me`, or `root` for root's password.

## When something is wrong

| problem | try |
| --- | --- |
| no sound, only "Dummy Output" in `wpctl status` | the host file needs the `sound` mixin (it is in `profiles.laptop`) |
| a sound card plugged in now isn't there | log out and in again |
| the desktop doesn't start | `Ctrl+Alt+F2` is a text console; log in as root there and read `/home/me/ly-session.log` |
| a service misbehaves | `doas s6-rc -a list` shows what runs; its log is `/var/log/NAME/current` |
| restart a service | `doas s6-svc -r /run/service/NAME` |
| a changed service still acts the old way | restart it: a rebuild doesn't |
| you want to change your password | [Change your password](#change-your-password): `passwd` doesn't work here |
| you know the systemd command | [If you know NixOS](how-it-works.md#if-you-know-nixos) |

When reporting a problem, include the laptop's model, the output of
`git -C /etc/sixos log -1`, your host file, and the log of what failed. Read
the log first and remove anything private.
