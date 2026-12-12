# The desktop: the ly login screen on tty1, which starts the mango Wayland
# compositor, with what mango's defaults expect: foot, rofi, sound
# (PipeWire), notifications (mako), screenshots, clipboard history, portals,
# a keyring (./session.nix).  Without it a machine boots to a text login on
# tty1.
#
# It starts PipeWire, but what makes the sound cards visible to it is the
# `sound` mixin; a host wants both (profiles/laptop.nix lists both).
#
# Fonts: DejaVu, Noto (with emoji) and Iosevka, which is the `monospace`
# font (foot's, and every other terminal's and editor's that asks for it).
#
# Touchscreen (mango 0.16.1, ./packages.nix): touches work, taps become clicks
# in programs without touch support, and on a touchscreen ./session.nix
# starts an on-screen keyboard (wvkbd, hidden), these edge swipes (lisgd):
#   in from the right   next workspace      in from the left   previous one
#   in from the bottom  mango's overview
# and sixos-corner, which makes the top-left corner a modifier key:
#   tap it              Hexecute            hold it            Super, so a
#   hold + two fingers  copy                                   second finger
#   hold + three        paste                                  drags a window
# Hexecute (draw a shape, it runs a command): teach it the shapes with
# `sixos-hexecute-learn`; they run `sixos-gesture keyboard | overview |
# workspace-left | workspace-right | volume-up | volume-down | mute`.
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
{ lib, settings, host, pkgs, desktop-pkgs, has-mixin, ... }:

let
  username = settings.username;
  uid = toString settings.uid;

  session = import ./session.nix {
    inherit lib desktop-pkgs uid;
    inherit (settings) session-commands;
    ca-file = "/run/current-system/etc/ssl/certs/ca-certificates.crt";
    locale-env = import ../base/locale.nix desktop-pkgs (settings.locale or "en_US.UTF-8");
    firefox = has-mixin "firefox";
    qutebrowser = has-mixin "qutebrowser";
  };
in
{
  sw.__input.paths.__append = session.packages;

  extra-configuration-links = {
    "etc/pam.d/ly".__assign = pkgs.writeText "pam-ly" (import ../base/pam-unix.nix desktop-pkgs.linux-pam);
    "etc/mango/config.conf".__assign = session.mango-config;
    "etc/mango/sixos.conf".__assign = session.sixos-conf;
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
    after = [
      host.targets.seatd
      host.targets.run-user
      host.targets.pam-helpers
    ]
    # so a session never starts sound before the cards are visible to it
    ++ lib.optional (has-mixin "sound") host.targets.sound-cards;
  };

  # nixpkgs' gnome-keyring starts (over D-Bus) the NixOS path
  # /run/wrappers/bin/gnome-keyring-daemon; NixOS puts a wrapper there that
  # may lock memory.  A plain link is enough: without that capability the
  # keyring just can't keep secrets out of swap (zram here, so in RAM anyway).
  targets.keyring-wrapper.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "keyring-wrapper-up" ''
      #!${pkgs.runtimeShell}
      ${pkgs.busybox}/bin/mkdir -p /run/wrappers/bin
      ${pkgs.busybox}/bin/ln -sfn ${desktop-pkgs.gnome-keyring}/bin/gnome-keyring-daemon /run/wrappers/bin/gnome-keyring-daemon
      true
    '';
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
