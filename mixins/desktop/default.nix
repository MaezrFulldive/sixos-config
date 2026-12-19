# The desktop: ly (login screen), mango (compositor), and what they need.
# ./session.nix starts your session, ./menu is the menu and its keys.
# Settings: session-commands, ly-settings, nnn-settings (./nnn-config.nix),
# menu-laptop, menu-idle, menu-keepassxc-database
{ lib, name, settings, host, pkgs, desktop-pkgs, has-mixin, has-package, personal, session-env, ... }:

let
  username = settings.username;
  uid = toString settings.uid;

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

  nnn = import ./nnn.nix { inherit lib; p = desktop-pkgs; };

  keyboard = import ../base/keyboard.nix { inherit settings desktop-pkgs; };

  session = import ./session.nix {
    inherit lib desktop-pkgs uid;
    inherit (settings) session-commands;
    dark-mode = personal.dark-mode or null;
    ca-file = "/run/current-system/etc/ssl/certs/ca-certificates.crt";
    locale-env = import ../base/locale.nix desktop-pkgs (settings.locale or "en_US.UTF-8")
      // (import ../base/timezone.nix desktop-pkgs (settings.timezone or "UTC")).env;
    inherit keyboard;
    extra-env = session-env;
    helium = has-package "helium";
    firefox = has-package "firefox";
    qutebrowser = has-mixin "qutebrowser" || has-package "qutebrowser";
    touchscreen = has-mixin "touchscreen";
    keepassxc = has-mixin "apps";
  };
in
assert idle-unknown == [ ] || throw "hosts/${name}.nix: menu-idle: unknown attribute(s) ${toString idle-unknown}; it has ${toString (lib.attrNames idle-defaults)}";
[{
  sw.__input.paths.__append = session.packages ++ menu.packages;
  # before busybox, so they win over its smaller versions (./nnn.nix)
  sw.__input.paths.__prepend = nnn.tools;

  # nnn's variables; `nnn-settings` wins
  session-env = lib.mapAttrs (_: v: { __assign = v; })
    (nnn.env // import ./nnn-config.nix { inherit lib; } (settings.nnn-settings or { }));

  # power off, reboot and suspend without a password
  doas-conf.__append = menu.doas-rules;

  extra-configuration-links = {
    "etc/pam.d/ly".__assign = pkgs.writeText "pam-ly" (import ../base/pam-unix.nix desktop-pkgs.linux-pam);
    "etc/pam.d/swaylock".__assign = pkgs.writeText "pam-swaylock" (import ../base/pam-unix.nix desktop-pkgs.linux-pam);
    # run xdg-etc again after a switch (../base/sixos-rebuild.nix)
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

  # lets mango use the screen and keyboard without being root
  targets.seatd.__assign = host.services.seatd {
    user = "root";
    group = "_video";
  };

  # Lets you mount archives, ssh servers and cloud storage without being root
  # (in nnn: ./nnn.nix). fusermount3 has to be setuid root, and libfuse looks
  # for it at this path.
  targets.fuse.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "fuse-up" ''
      #!${pkgs.runtimeShell}
      ${modprobe} fuse
      PATH=${pkgs.busybox}/bin
      new=/run/wrappers/bin/.fusermount3.tmp
      mkdir -p /run/wrappers/bin
      cp ${desktop-pkgs.fuse3}/bin/fusermount3 $new &&
        chown root:root $new &&
        chmod 4511 $new &&
        mv -f $new /run/wrappers/bin/fusermount3
      true
    '';
    passthru.after = [ host.targets.mounts.proc host.targets.mounts.sys ];
  };

  # logind's job on other systems
  targets.run-user.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "run-user-up" ''
      #!${pkgs.runtimeShell} -e
      ${pkgs.busybox}/bin/mkdir -p /run/user
      ${pkgs.busybox}/bin/mkdir -p -m 0700 /run/user/${uid}
      ${pkgs.busybox}/bin/chown ${uid}:${uid} /run/user/${uid}
    '';
    passthru.after = [ host.targets.mounts."" ];
  };

  targets.ly.__assign = host.services.ly-dm {
    package = desktop-pkgs.ly;
    tty = 1;
    settings = {
      # leave only mango in ly's list of sessions
      shell = false;
      xinitrc = null;     # no X11
      xsessions = null;
    } // (settings.ly-settings or { });
    default-user = username;
    # Show the login screen early, as soon as there's a keyboard. The session
    # waits for everything else (session-ready).
    devices = [ host.targets.login-input ];
    after = [
      host.targets.run-user
      host.targets.pam-helpers
    ];
  };

  # Load the drivers ly needs before all the others: the keyboard, and the
  # clock, because the disk only becomes writable once the clock is set.
  targets.login-input.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "login-input-up" ''
      #!${pkgs.runtimeShell}
      ${modprobe} -a rtc_cmos i8042 atkbd xhci_pci usbhid hid_generic
      true
    '';
    passthru.essential = true;
    passthru.after = [ host.targets.mounts.proc host.targets.mounts.sys ];
  };

  # The graphics driver, also early. Nothing depends on this, so a driver that
  # hangs can't block the login screen. 0x03 is PCI's "display".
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

  # Creates /run/session-ready once the hardware has settled: no new devices
  # for a second, and the ones we need have the right group. mango-session
  # waits for it. This usually finishes while you type your password.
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
    ++ lib.optional (has-mixin "sound") host.targets.sound-cards;
  };

  # Programs started outside the session look in /etc/xdg.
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

  # let you change the screen brightness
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

# let you change the power profile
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

# Don't ask for a password before the keyboard layout is set.
(lib.optionalAttrs (!keyboard.is-default) {
  targets.ly.__input.after = after: after ++ [ host.targets.console-keymap ];
})
]
