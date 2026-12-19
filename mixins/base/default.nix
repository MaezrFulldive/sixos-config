# What every machine needs: users, the basic programs, /etc, the clock, the
# nix-daemon. Always first in a host's list.
# Settings: username (required), uid, packages, locale, timezone,
# keyboard-layout, keyboard-variant, console-keymap
{ lib, infuse, sources, name, settings, personal, session-env, host, pkgs, desktop-pkgs, ... }:

let
  username = settings.username
    or (throw "hosts/${name}.nix: settings.username is missing (your user name)");
  inherit (settings) uid;

  ca-file = "/run/current-system/etc/ssl/certs/ca-certificates.crt";

  # before busybox in PATH, to win over its smaller versions
  tools-before-busybox = with desktop-pkgs; [ vim less iproute2 wget procps ];

  sixos-rebuild = import ./sixos-rebuild.nix { inherit pkgs desktop-pkgs; };

  pam-unix = import ./pam-unix.nix;

  # Nix from the newer nixpkgs. sixos's own default is too old to build
  # today's packages: they fail with "/setup: No such file or directory".
  nix-package = desktop-pkgs.nix;

  locale-env = import ./locale.nix desktop-pkgs (settings.locale or "en_US.UTF-8");
  timezone = import ./timezone.nix desktop-pkgs (settings.timezone or "UTC");
  keyboard = import ./keyboard.nix { inherit settings desktop-pkgs; };
in
[{

  # --- Packages ---

  canonical.__assign = "x86_64-unknown-linux-gnu";

  pkgs.__assign = import sources.nixpkgs-path {
    localSystem = "x86_64-linux";
    overlays = import (sources.sixos-path + "/pkgs/overlays.nix") { inherit lib infuse; } ++ [
      # sixos patches busybox, and nix contains a busybox. Giving nix the
      # unpatched one means nix doesn't have to be compiled.
      (final: prev: {
        busybox-sandbox-shell = (import sources.nixpkgs-path {
          localSystem = "x86_64-linux";
          config = { };
          overlays = [ ];
        }).busybox-sandbox-shell;
      })
    ];
  };

  # the system's programs: /run/current-system/sw
  sw.__assign = pkgs.buildEnv {
    name = "sixos-sw";
    ignoreCollisions = true; # e.g. busybox and bash both provide bin/sh; first one wins
    paths =
      tools-before-busybox
      # sixos needs these
      ++ (with pkgs; [ busybox s6 s6-rc doas bashInteractive ])
      ++ [ nix-package ]            # `nix`, `nix-build`, `nix-shell` (above)
      ++ [ sixos-rebuild ]
      ++ [ desktop-pkgs.chrony ]    # chronyc tracking: is the clock right?
      ++ settings.packages desktop-pkgs;
  };

  # files in /run/current-system/etc, which /etc links to
  extra-configuration-links.__assign = {
    "etc/pam.d/doas" = pkgs.writeText "pam-doas" (pam-unix pkgs.linux-pam);

    # Must exist on every host. Without it, pam_limits refuses every login.
    "etc/security/limits.conf" = pkgs.writeText "limits-default" ''
      # No rlimit changes on this host.  mixins/sound.nix replaces this
      # file when the machine has a sound card.
    '';
    # anything without its own file is denied
    "etc/pam.d/other" = pkgs.writeText "pam-other" ''
      auth     required ${pkgs.linux-pam}/lib/security/pam_deny.so
      account  required ${pkgs.linux-pam}/lib/security/pam_deny.so
      password required ${pkgs.linux-pam}/lib/security/pam_deny.so
      session  required ${pkgs.linux-pam}/lib/security/pam_deny.so
    '';
    "etc/zoneinfo" = timezone.zoneinfo;
    "etc/localtime" = timezone.localtime;
    "etc/profile" = pkgs.writeText "profile" (''
      # /run/six/bin first: that's where the setuid-root doas lives.
      # /run/wrappers/bin has the other setuid helpers, like fusermount3.
      export PATH=/run/six/bin:/run/wrappers/bin:/run/current-system/sw/bin
      # .desktop files (the launcher: sixos-launcher), icons, D-Bus services, man pages ...
      export XDG_DATA_DIRS=/run/current-system/sw/share
      # https certificates, for git, curl, nix ...
      export SSL_CERT_FILE=${ca-file}
      export NIX_SSL_CERT_FILE=${ca-file}
      # What <nixpkgs> means, for `nix-shell -p fastfetch` and `nix-build
      # '<nixpkgs>' -A ...`.  There are no nix-channels here (nothing runs
      # `nix-channel --update`), so without this Nix has an empty search
      # path and any <nixpkgs> fails: "file 'nixpkgs' was not found in the
      # Nix search path".  It is the same nixpkgs the desktop is built from
      # (pins.json, updated weekly), so an ad-hoc shell reuses what the
      # system already has instead of downloading another tree.
      export NIX_PATH=nixpkgs=/run/current-system/etc/nixpkgs
      export EDITOR=vim PAGER=less
      export TZ=${timezone.env.TZ} TZDIR=${timezone.env.TZDIR}
      export LANG=${locale-env.LANG} LOCALE_ARCHIVE_2_27=${locale-env.LOCALE_ARCHIVE_2_27}
      # what mixins set with `session-env.NAME.__assign = "value";`
    '' + lib.concatStrings (lib.mapAttrsToList
      (k: v: "export ${k}=${lib.escapeShellArg v}\n") session-env));
    "etc/nix/nix.conf" = pkgs.writeText "nix.conf" ''
      build-users-group = _nixbld
      ssl-cert-file = ${ca-file}
      # What <nixpkgs> means.  /etc/profile exports NIX_PATH too, but only
      # login shells read it: a terminal started by the compositor runs a
      # non-login shell, and there `nix-shell -p fastfetch` still failed
      # with "file 'nixpkgs' was not found in the Nix search path".  Set
      # here it holds for every shell, every script, and for root.
      nix-path = nixpkgs=/run/current-system/etc/nixpkgs
    '';
    # root runs git in /etc/sixos too, though it belongs to you
    "etc/gitconfig" = pkgs.writeText "gitconfig" (''
      [safe]
      	directory = /etc/sixos
    '' + lib.optionalString (personal ? name && personal ? email) ''
      [user]
      	name = ${personal.name}
      	email = ${personal.email}
    '');
    # Run etc-ssl (below) again after a switch; see sixos-rebuild.nix.
    "etc/redo-on-switch/etc-ssl" = pkgs.writeText "redo-etc-ssl"
      "the etc-ssl target makes links in /etc; re-run it on every switch\n";
    # Without this file, services that run as a user fail to start ("unable to
    # get supplementary groups").
    "etc/nsswitch.conf" = pkgs.writeText "nsswitch.conf" ''
      passwd:    files
      group:     files
      shadow:    files
      hosts:     files dns
      networks:  files
      protocols: files
      services:  files
    '';
    # what <nixpkgs> means, so that `nix-shell -p` works
    "etc/nixpkgs" = sources.nixpkgs-desktop-path;
    "etc/ssl/certs/ca-certificates.crt" = "${desktop-pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
    "etc/ssl/certs/ca-bundle.crt" = "${desktop-pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
    "etc/ssl/cert.pem" = "${desktop-pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
  };

  # --- Users ---

  # "x": the password hash is in /etc/shadow, which the installer writes
  users.root.hashed-password.__assign = "x";
  users.${username}.__assign = {
    inherit uid;
    hashed-password = "x";
    home-directory = "/home/${username}";
    shell = "${pkgs.bashInteractive}/bin/bash";
    groups = [ "wheel" "_video" "_input" "_audio" ];
  };

  # sixos's default lets wheel use doas without a password
  doas-conf.__assign = [
    "permit nopass root"
    "permit :wheel"
  ];

  # --- Services ---

  # The clock. If it's wrong, every https site fails. nixpkgs' chrony wants
  # /var/run/chrony, which doesn't exist here.
  targets.chrony.__assign = host.services.chrony {
    package = desktop-pkgs.chrony;
    log-dir = "/run/chrony";
    conf-text = ''
      pidfile /run/chrony/chronyd.pid
      bindcmdaddress /run/chrony/chronyd.sock
      pool pool.ntp.org iburst
      makestep 1 -1
      rtcsync
    '';
  };

  # the timezone for every service (patches/sixos/0010)
  boot.timezone.__assign = timezone.env;

  # compressed swap in RAM
  targets.zram.__assign = host.services.zram { size-percent = 50; };

  # doas and the screen lock check passwords through this setuid helper, and
  # nixpkgs' PAM looks for it at this path.
  targets.pam-helpers.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "pam-helpers-up" ''
      #!${pkgs.runtimeShell} -e
      ${pkgs.busybox}/bin/mkdir -p /run/wrappers/bin
      ${pkgs.busybox}/bin/cp ${pkgs.linux-pam}/bin/unix_chkpwd /run/wrappers/bin/.unix_chkpwd.tmp
      ${pkgs.busybox}/bin/chown root:root /run/wrappers/bin/.unix_chkpwd.tmp
      ${pkgs.busybox}/bin/chmod 4511 /run/wrappers/bin/.unix_chkpwd.tmp
      ${pkgs.busybox}/bin/mv -f /run/wrappers/bin/.unix_chkpwd.tmp /run/wrappers/bin/unix_chkpwd
    '';
  };

  # /etc/sixos belongs to you, so git there uses your SSH key. Changing the
  # system still needs doas.
  targets.sixos-config-owner.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "sixos-config-owner-up" ''
      #!${pkgs.runtimeShell}
      d=/etc/sixos
      [ -d "$d" ] || exit 0
      # Unconditional, and the whole clone: testing only the top directory
      # missed the case this is really for.  `doas git ...` in there (an old
      # habit -- docs/configuring.md says not to) leaves root-owned
      # directories under .git/objects, and git then can't write an object
      # whose hash lands in one of them: "insufficient permission for adding
      # an object to repository database".  The top directory stays yours
      # throughout, so a check on it would skip the repair.  A few hundred
      # files, so doing it every boot costs nothing.
      ${pkgs.busybox}/bin/chown -R ${toString uid}:${toString uid} "$d"
      true
    '';
    passthru.after = [ host.targets.mounts."" ];
  };

  # Links from /etc into the current system.
  targets.etc-ssl.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "etc-ssl-up" ''
      #!${pkgs.runtimeShell}
      for d in ssl nix gitconfig nsswitch.conf zoneinfo localtime; do
        want=/run/current-system/etc/$d
        if [ -L /etc/$d ]; then
          # A link already: replace it only if it points somewhere else.
          # /etc/nix pointed at a misspelled /run/curent-system, so nix.conf
          # was never read; the old test skipped any existing link forever.
          [ "$(${pkgs.busybox}/bin/readlink /etc/$d)" = "$want" ] ||
            ${pkgs.busybox}/bin/ln -sfn "$want" /etc/$d || true
        elif [ ! -e /etc/$d ]; then
          ${pkgs.busybox}/bin/ln -s "$want" /etc/$d || true
        fi
        # A real file or directory at /etc/$d is left alone.
      done
      true
    '';
    passthru.after = [ host.targets.mounts."" ];
  };

  # it can start before /etc/ssl exists, so say where the certificates are
  targets.nix-daemon.__assign = host.services.nix-daemon {
    package = nix-package;
    options.ssl-cert-file = ca-file;
  };

}

# The keyboard on the console and the login screen. The kernel starts with a
# US one, so that needs nothing.
(lib.optionalAttrs (!keyboard.is-default) {
  targets.console-keymap.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "console-keymap-up" ''
      #!${pkgs.runtimeShell}
      ${desktop-pkgs.busybox}/bin/loadkmap < ${keyboard.keymap}
      true
    '';
  };
})

# only with the sshd mixin
{ targets = t: builtins.removeAttrs t [ "sshd" ]; }
]
