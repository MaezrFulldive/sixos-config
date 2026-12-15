# The desktop: the ly login screen on tty1, which starts the mango Wayland
# compositor, with what mango's defaults expect: foot, the menu, sound
# (PipeWire), notifications (mako), screenshots, clipboard history, portals
# (./session.nix).  Without it a machine boots to a text login on tty1.
#
# The keyring -- what answers when a program wants to store a password -- is
# KeePassXC, on a host that also has the `apps` mixin, which is where
# KeePassXC comes from; see `secrets` in ./session.nix.  Without that mixin
# the machine has no keyring at all, and a program that wants one is told
# there is nowhere to store a password.
#
# It starts PipeWire, but what makes the sound cards visible to it is the
# `sound` mixin; a host wants both (profiles/laptop.nix lists both).
#
# Fonts: DejaVu, Noto (with emoji) and Iosevka, which is the `monospace`
# font (foot's, and every other terminal's and editor's that asks for it).
#
# The menu is instantmenu, and ./menu has the launcher, the emoji and
# kaomoji pickers, the clipboard history, the KeePassXC passwords, the
# window switcher, the saved window layouts, the lock/log out/power off menu
# and the power profiles, all of them one program each and all of them in
# `sixos-menu` (Super+A).  `menu-laptop = false;` leaves out the part only a
# laptop wants.
#
# mango (0.16.1, ./packages.nix) takes touches and a drawing tablet's pen,
# and four fingers on the touchpad switch workspaces.  What makes a *touch-
# screen* usable on its own -- the on-screen keyboard, the edge swipes, the
# corner key, Hexecute -- is the `touchscreen` mixin, on top of this one;
# this mixin only adds the `source=` line that pulls in its mango settings.
#
# Add a browser with the firefox and/or qutebrowser mixins.  Firefox is the
# default browser when the host has it, else qutebrowser.
#
# Settings (hosts/<name>.nix):
#   session-commands   programs started when you log in through ly, and
#                      stopped when mango exits, e.g. [ "waybar" ]
#                      (docs/services.md; sound is always started)
#   ly-settings        extra settings for /etc/ly/config.ini, see
#                      https://codeberg.org/fairyglade/ly (res/config.ini)
#   menu-laptop        the menu utilities only a laptop wants -- the power
#                      profiles, and the target that lets you change them
#                      without being root.  true by default; set it to false
#                      on a machine with no battery (./menu).
#   menu-idle          when the screen locks and when the screens turn off,
#                      in minutes: { lock = 10; screen-off = 12; }; 0 turns
#                      one of them off, both 0 turns the whole thing off
#   menu-keepassxc-database
#                      which .kdbx `sixos-pass` opens (default: the first
#                      one under your home directory)
{ lib, name, settings, host, pkgs, desktop-pkgs, has-mixin, ... }:

let
  username = settings.username;
  uid = toString settings.uid;

  # kmod, as mdevd uses (patches/sixos/0008); the modules are the booted
  # system's, whichever configuration is active
  modprobe = "${pkgs.kmod}/bin/modprobe -q -b -d /run/booted-system/kernel-modules";

  idle-defaults = { lock = 10; screen-off = 12; };
  idle = idle-defaults // (settings.menu-idle or { });
  idle-unknown = lib.subtractLists (lib.attrNames idle-defaults) (lib.attrNames idle);

  menu = import ./menu {
    inherit lib;
    p = desktop-pkgs;
    inherit (import ./packages.nix { inherit lib; p = desktop-pkgs; }) instantmenu mangowc;
    laptop = settings.menu-laptop or true;
    inherit idle;
    keepassxc = has-mixin "apps";
    fingerprint = has-mixin "fingerprint";
    keepassxc-database = settings.menu-keepassxc-database or null;
  };

  keyboard = import ../base/keyboard.nix { inherit settings desktop-pkgs; };

  session = import ./session.nix {
    inherit lib desktop-pkgs uid;
    inherit (settings) session-commands;
    ca-file = "/run/current-system/etc/ssl/certs/ca-certificates.crt";
    locale-env = import ../base/locale.nix desktop-pkgs (settings.locale or "en_US.UTF-8")
      // (import ../base/timezone.nix desktop-pkgs (settings.timezone or "UTC")).env;
    inherit keyboard;
    helium = has-mixin "helium";
    firefox = has-mixin "firefox";
    qutebrowser = has-mixin "qutebrowser";
    touchscreen = has-mixin "touchscreen";
    keepassxc = has-mixin "apps";
  };
in
assert idle-unknown == [ ] || throw "hosts/${name}.nix: menu-idle: unknown attribute(s) ${toString idle-unknown}; it has ${toString (lib.attrNames idle-defaults)}";
[{
  sw.__input.paths.__append = session.packages ++ menu.packages;

  # Power off, reboot and suspend from the menu, which need root
  # (mixins/desktop/menu, sixos-power-do).  The base mixin's `permit :wheel`
  # comes first and still asks for a password for everything else.
  doas-conf.__append = menu.doas-rules;

  extra-configuration-links = {
    "etc/pam.d/ly".__assign = pkgs.writeText "pam-ly" (import ../base/pam-unix.nix desktop-pkgs.linux-pam);
    # the screen locker checks your password the same way doas and ly do
    # (it needs the pam-helpers target's unix_chkpwd too, from the base mixin)
    "etc/pam.d/swaylock".__assign = pkgs.writeText "pam-swaylock" (import ../base/pam-unix.nix desktop-pkgs.linux-pam);
    # The xdg-etc target below makes the link in /etc that this stands for,
    # and s6-rc-update leaves an already-up oneshot alone even when its script
    # changed, so nothing else would run it before the next boot.
    "etc/redo-on-switch/xdg-etc".__assign = pkgs.writeText "redo-xdg-etc"
      "the xdg-etc target makes a link in /etc; re-run it on every switch\n";
    "etc/mango/config.conf".__assign = session.mango-config;
    "etc/mango/sixos.conf".__assign = session.sixos-conf;
    "etc/mango/menu.conf".__assign = menu.menu-conf;
    "etc/fonts/fonts.conf".__assign = desktop-pkgs.makeFontsConf {
      fontDirectories = with desktop-pkgs; [
        dejavu_fonts noto-fonts noto-fonts-color-emoji iosevka
        nerd-fonts.symbols-only   # icons (yazi, prompts) next to any font
      ];
    };
    # fonts.conf above reads /etc/fonts/conf.d
    "etc/fonts/conf.d/60-sixos-monospace.conf".__assign = pkgs.writeText "60-sixos-monospace.conf" ''
      <?xml version="1.0"?>
      <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
      <fontconfig>
        <alias>
          <family>monospace</family>
          <prefer><family>Iosevka</family></prefer>
        </alias>
      </fontconfig>
    '';
  };

  # Seat management, so mango can use the GPU and input devices without
  # running as root.  Any member of _video may take the seat.
  targets.seatd.__assign = host.services.seatd {
    user = "root";
    group = "_video";
  };

  # ly sets XDG_RUNTIME_DIR=/run/user/<uid> but doesn't create it (on other
  # distros logind does that), so create it at boot.
  targets.run-user.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "run-user-up" ''
      #!${pkgs.runtimeShell} -e
      ${pkgs.busybox}/bin/mkdir -p /run/user
      ${pkgs.busybox}/bin/mkdir -p -m 0700 /run/user/${uid}
      ${pkgs.busybox}/bin/chown ${uid}:${uid} /run/user/${uid}
    '';
    passthru.after = [ host.targets.mounts."" ];
  };

  # Login screen on tty1 (patches/sixos/0004-ly-service.patch)
  targets.ly.__assign = host.services.ly-dm {
    package = desktop-pkgs.ly;
    tty = 1;
    settings = {
      # mango is the only session, so it is always the one ly starts.
      # (ly's built-in "shell" and "xinitrc" sessions would otherwise be
      # listed first and preselected; tty2 has a console login if you need
      # a plain shell.)
      shell = false;
      xinitrc = null;     # no X11
      xsessions = null;
    } // (settings.ly-settings or { });
    default-user = username;
    # Only what a login screen needs: not coldplug, and so not seatd or the
    # sound cards either.  Those are the session's business, and the session
    # waits for them itself (session-ready below).
    devices = [ host.targets.login-input ];
    after = [
      host.targets.run-user
      host.targets.pam-helpers
    ];
  };

  # The drivers the login screen can't do without, loaded ahead of mdevd's
  # coldplug, which gets to them only after everything else in the machine:
  # the built-in keyboard (i8042, atkbd), USB keyboards, and the clock.  A
  # keyboard that needs some other driver still works, once coldplug has
  # reached it.  Loading a module twice, or one whose hardware isn't there,
  # does no harm.
  #
  # The clock is here because the root filesystem is remounted read-write
  # only after it is set, and ly needs a writable disk.  hwclock waits for
  # this target, by name, when there is one (patches/sixos/0009).
  targets.login-input.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "login-input-up" ''
      #!${pkgs.runtimeShell}
      ${modprobe} -a rtc_cmos i8042 atkbd xhci_pci usbhid hid_generic
      true
    '';
    passthru.essential = true;
    passthru.after = [ host.targets.mounts.proc host.targets.mounts.sys ];
  };

  # ly is drawn after the GPU's driver has taken over the console
  # (`wait-for-gpu` in patches/sixos/0004), so load that early too.  Its own
  # target, which nothing depends on: a driver that hangs must not take the
  # root filesystem and the login screen with it.  PCI class 0x03 is
  # "display controller".
  targets.login-gpu.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "login-gpu-up" ''
      #!${pkgs.runtimeShell}
      for dev in /sys/bus/pci/devices/*; do
        case "$(${pkgs.busybox}/bin/cat "$dev/class")" in
          0x03*) ${modprobe} "$(${pkgs.busybox}/bin/cat "$dev/modalias")" ;;
        esac
      done
      true
    '';
    passthru.after = [ host.targets.mounts.proc host.targets.mounts.sys ];
  };

  # /run/session-ready: the devices a *session* needs are there.  ly no longer
  # waits for them, so someone quick could log in before the GPU belongs to
  # _video; mango-session waits for this file (session.nix).
  #
  # Drivers go on finding devices after coldplug is done (the touchpad is
  # late, and sixos-touch looks for it only once), so this waits until the
  # kernel has announced nothing new for a second and mdevd has given every
  # input device and the GPU to its group -- ten seconds at most.  It
  # happens while you type your password.
  targets.session-ready.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "session-ready-up" ''
      #!${pkgs.runtimeShell}
      PATH=${pkgs.busybox}/bin
      last= quiet=0
      for _ in $(seq 100); do
        seq=$(cat /sys/kernel/uevent_seqnum)
        if [ "$seq" = "$last" ]; then quiet=$((quiet + 1)); else quiet=0; fi
        last=$seq
        if [ $quiet -ge 10 ]; then
          pending=
          for node in /dev/input/event* /dev/dri/card* /dev/dri/renderD*; do
            [ -c "$node" ] && [ "$(stat -c %G "$node")" = root ] && pending=yes
          done
          [ -z "$pending" ] && break
        fi
        sleep 0.1
      done
      : > /run/session-ready
    '';
    passthru.after = [
      host.targets.global.coldplug
      host.targets.seatd
    ]
    # so a session never starts sound before the cards are visible to it
    ++ lib.optional (has-mixin "sound") host.targets.sound-cards;
  };

  # /etc/xdg -> the session's own xdg directory.  XDG_CONFIG_DIRS points every
  # program *in* the session at sw/etc/xdg; a program started from somewhere
  # that never set it -- a tty, an ssh login, a .desktop file run by something
  # outside mango -- falls back to the spec's default of /etc/xdg instead, and
  # this is what makes that the same directory.  GTK is the one that notices:
  # without it such a program reads no gtk-3.0/settings.ini and comes up
  # unthemed next to everything else.
  #
  # It is *not* what makes the portal backends find their config -- they are
  # given it on the command line (`portal-services` in ./session.nix).
  targets.xdg-etc.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "xdg-etc-up" ''
      #!${pkgs.runtimeShell}
      want=/run/current-system/sw/etc/xdg
      if [ -L /etc/xdg ]; then
        [ "$(${pkgs.busybox}/bin/readlink /etc/xdg)" = "$want" ] ||
          ${pkgs.busybox}/bin/ln -sfn "$want" /etc/xdg || true
      elif [ ! -e /etc/xdg ]; then
        ${pkgs.busybox}/bin/ln -s "$want" /etc/xdg || true
      fi
      # A real directory at /etc/xdg is left alone, like the etc-ssl target's.
      true
    '';
    passthru.after = [ host.targets.mounts."" ];
  };

  # Let members of _video change the screen brightness (brightnessctl, the
  # brightness keys); on other distributions udev rules do this.
  targets.backlight.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "backlight-up" ''
      #!${pkgs.runtimeShell}
      # the GPU driver may create the backlight a little after boot
      for _ in $(${pkgs.busybox}/bin/seq 100); do
        [ -e /sys/class/backlight ] && [ -n "$(${pkgs.busybox}/bin/ls /sys/class/backlight)" ] && break
        ${pkgs.busybox}/bin/sleep 0.1
      done
      for f in /sys/class/backlight/*/brightness; do
        [ -e "$f" ] || continue
        ${pkgs.busybox}/bin/chgrp _video "$f" && ${pkgs.busybox}/bin/chmod g+w "$f"
      done
      true
    '';
    passthru.after = [ host.targets.global.coldplug ];
  };
}

# The power profiles (mixins/desktop/menu, sixos-power-profile): the same
# idea as the backlight above, for the three files that say how hard the CPU
# may work.  Without this they belong to root and changing a profile would
# need doas every time; with it `sixos-power-profile` is just three writes.
#
# Only on a host that wants the laptop utilities (`menu-laptop`): a machine
# that never runs on a battery has nothing to switch between.
(lib.optionalAttrs (settings.menu-laptop or true) {
  targets.power-profile.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "power-profile-up" ''
      #!${pkgs.runtimeShell}
      for f in /sys/firmware/acpi/platform_profile \
               /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor \
               /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference; do
        [ -e "$f" ] || continue
        ${pkgs.busybox}/bin/chgrp _video "$f" && ${pkgs.busybox}/bin/chmod g+w "$f"
      done
      true
    '';
    passthru.after = [ host.targets.global.coldplug ];
  };
})

# The login screen asks for a password, so it waits for the right keyboard
# (mixins/base/keyboard.nix)
(lib.optionalAttrs (!keyboard.is-default) {
  targets.ly.__input.after = after: after ++ [ host.targets.console-keymap ];
})
]
