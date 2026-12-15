# What every machine needs, first in every host's list: the package sets,
# the system's programs (`sw`), /etc, users and doas, and the base services
# (the clock, zram swap, the nix-daemon).
#
# Settings (hosts/<name>.nix):
#   username      your user name (required)
#   uid           your user id (default 1000)
#   packages      more programs, from desktop-pkgs: `pkgs: with pkgs; [ thunderbird ]`
#   locale        LANG, "en_US.UTF-8" by default (./locale.nix)
#   timezone      "Europe/Berlin"; "UTC" by default (./timezone.nix)
#   keyboard-layout, keyboard-variant
#                 the desktop's keyboard, in xkb's names: "de", "nodeadkeys"
#                 ("us" by default)
#   console-keymap  the login screen's and the console's, in kbd's names:
#                 "de-latin1" (by default keyboard-layout's; ./keyboard.nix)
#
# Other mixins add their programs with
#   sw.__input.paths.__append = [ ... ];
{ lib, infuse, sources, name, settings, host, pkgs, desktop-pkgs, ... }:

let
  username = settings.username
    or (throw "hosts/${name}.nix: settings.username is missing (your user name)");
  inherit (settings) uid;

  # TLS certificates (Mozilla's list, as on NixOS).  Without them git, curl
  # and nix can't use https.  They are in /run/current-system/etc/ssl, and
  # /etc/ssl links there (the etc-ssl target below), so updates replace them.
  ca-file = "/run/current-system/etc/ssl/certs/ca-certificates.crt";

  # Basic tools that come before busybox in $PATH, so they win over its
  # smaller versions of the same commands
  tools-before-busybox = with desktop-pkgs; [ vim less iproute2 wget procps ];

  # `sixos-rebuild switch` and friends (docs/configuring.md).  It needs the
  # base pkgs too, for the s6-rc that matches the live database.
  sixos-rebuild = import ./sixos-rebuild.nix { inherit pkgs desktop-pkgs; };

  pam-unix = import ./pam-unix.nix;

  # The Nix this machine builds with: the nix-daemon's, and the `nix` in
  # $PATH, so the two can't drift apart.  It comes from the desktop
  # nixpkgs, which is a current NixOS release, and not from the base one,
  # whose Nix is 2.18 (from 2023).
  #
  # Nix has to be new enough for the nixpkgs it builds.  Today's nixpkgs
  # builds every package with `__structuredAttrs`, where the build reads
  # its variables from a file whose name Nix passes in $NIX_ATTRS_SH_FILE.
  # Nix 2.3 -- what sixos's nix-daemon service runs unless it is given a
  # package -- never sets it, so $stdenv is empty and the build dies on its
  # first line:
  #
  #   source-stdenv.sh: line 2: /setup: No such file or directory
  #
  # Nothing of this shows while every package comes from the binary cache,
  # which is why the machine looked fine until the desktop mixin needed
  # builds of its own (mango 0.16, Hexecute) and `sixos-rebuild switch`
  # started failing.  2.18 sets the variable and would be enough for that,
  # but it already needs humouring elsewhere (lib/sources.nix fetches all
  # refs because old Nix reads a `ref` as a branch name), and the next
  # nixpkgs release could raise the bar again.  Following the desktop pin
  # keeps Nix as new as the nixpkgs it has to build, and it comes prebuilt
  # from cache.nixos.org.
  nix-package = desktop-pkgs.nix;

  locale-env = import ./locale.nix desktop-pkgs (settings.locale or "en_US.UTF-8");
  timezone = import ./timezone.nix desktop-pkgs (settings.timezone or "UTC");
  keyboard = import ./keyboard.nix { inherit settings desktop-pkgs; };
in
[{

  ##########################################################################
  # Platform and package set
  ##########################################################################

  canonical.__assign = "x86_64-unknown-linux-gnu";

  pkgs.__assign = import sources.nixpkgs-path {
    localSystem = "x86_64-linux";
    overlays = import (sources.sixos-path + "/pkgs/overlays.nix") { inherit lib infuse; } ++ [
      # sixos patches busybox (for its modprobe), and nix embeds a static
      # busybox as its build sandbox's /bin/sh, so every nix would be
      # recompiled.  The sandbox shell doesn't need the patch: with the
      # unpatched one, nix comes prebuilt from cache.nixos.org.
      (final: prev: {
        busybox-sandbox-shell = (import sources.nixpkgs-path {
          localSystem = "x86_64-linux";
          config = { };
          overlays = [ ];
        }).busybox-sandbox-shell;
      })
    ];
  };

  # Everything in here ends up in $PATH (/run/current-system/sw/bin).  Other
  # mixins append their programs.  Its share/ has the .desktop files, icons
  # and D-Bus services, its lib/dri mesa's GPU drivers (/run/opengl-driver).
  sw.__assign = pkgs.buildEnv {
    name = "sixos-sw";
    ignoreCollisions = true; # e.g. busybox and bash both provide bin/sh; first one wins
    paths =
      tools-before-busybox
      # required by sixos itself
      ++ (with pkgs; [ busybox s6 s6-rc doas bashInteractive ])
      ++ [ nix-package ]            # `nix`, `nix-build`, `nix-shell` (above)
      ++ [ sixos-rebuild ]
      ++ [ desktop-pkgs.chrony ]    # chronyc tracking: is the clock right?
      ++ settings.packages desktop-pkgs;
  };

  # Files under /run/current-system/etc/.  The installer links /etc/pam.d,
  # /etc/mango, /etc/fonts, /etc/ssl, /etc/nix and /etc/gitconfig to them
  # once; /etc/profile is linked automatically on first boot.
  extra-configuration-links.__assign = {
    "etc/pam.d/doas" = pkgs.writeText "pam-doas" (pam-unix pkgs.linux-pam);

    # Every PAM stack here ends in `session required pam_limits.so
    # conf=/run/current-system/etc/security/limits.conf`, and pam_limits
    # fails a session outright when a conf= it was handed explicitly isn't
    # there -- which `required` turns into "nobody can log in".  So the
    # file exists on every host, whether or not anything has limits to set.
    # The mixin that does -- sound, for realtime audio -- assigns this same
    # key and replaces it.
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
    "etc/profile" = pkgs.writeText "profile" ''
      # /run/six/bin first: that's where the setuid-root doas lives
      export PATH=/run/six/bin:/run/current-system/sw/bin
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
    '';
    # for Nix run as root (deploy, nextboot): sixos's build group is
    # _nixbld, not Nix's default `nixbld`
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
    # /etc/sixos belongs to you (the sixos-config-owner target below), so
    # git refuses to read it as *root* ("dubious ownership") -- which
    # `doas git -C /etc/sixos ...` and anything root runs there would hit.
    "etc/gitconfig" = pkgs.writeText "gitconfig" ''
      [safe]
      	directory = /etc/sixos
    '';
    # A oneshot that `sixos-rebuild switch` is to run again, because its work
    # is outside the store: the etc-ssl target below makes links in /etc, and
    # s6-rc-update leaves an already-up oneshot alone even when its script
    # changed -- so nothing else would run it before the next boot
    # (./sixos-rebuild.nix; the dotfiles mixin marks its own the same way).
    "etc/redo-on-switch/etc-ssl" = pkgs.writeText "redo-etc-ssl"
      "the etc-ssl target makes links in /etc; re-run it on every switch\n";
    # Where users, groups and host names come from.  glibc copes without
    # this file, but then leaves errno set after reading /etc/group, which
    # s6-setuidgid (services that run as a user, e.g. syncthing) takes for
    # an error: "unable to get supplementary groups ...: No such file".
    "etc/nsswitch.conf" = pkgs.writeText "nsswitch.conf" ''
      passwd:    files
      group:     files
      shadow:    files
      hosts:     files dns
      networks:  files
      protocols: files
      services:  files
    '';
    # <nixpkgs> for `nix-shell -p ...`, under a name that does not change
    # when pins.json does, so nothing has to be re-exported after an update:
    # the link stays, its content follows each switch.
    "etc/nixpkgs" = sources.nixpkgs-desktop-path;
    "etc/ssl/certs/ca-certificates.crt" = "${desktop-pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
    "etc/ssl/certs/ca-bundle.crt" = "${desktop-pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
    # where nixpkgs' git/curl look when SSL_CERT_FILE isn't set (e.g. with doas)
    "etc/ssl/cert.pem" = "${desktop-pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
  };

  ##########################################################################
  # Users and passwords
  ##########################################################################

  # "x" means: the real password hash is in /etc/shadow (written by the installer)
  users.root.hashed-password.__assign = "x";
  users.${username}.__assign = {
    inherit uid;
    hashed-password = "x";
    home-directory = "/home/${username}";
    shell = "${pkgs.bashInteractive}/bin/bash";
    groups = [ "wheel" "_video" "_input" "_audio" ];
  };

  # doas: root needs no password; members of wheel must type theirs.
  # (sixos's default is "permit nopass :wheel".)
  doas-conf.__assign = [
    "permit nopass root"
    "permit :wheel"
  ];

  ##########################################################################
  # Services (each target is started at boot)
  ##########################################################################

  # Keep the clock right, from pool.ntp.org.  With a wrong clock every https
  # certificate looks expired or not yet valid, so browsers, git, curl and
  # nix all fail.  chronyd keeps retrying until the network is up, steps the
  # clock whenever it is off by more than a second (e.g. after a suspend),
  # and keeps the hardware clock in sync.  `chronyc tracking` shows it.
  # nixpkgs' chrony keeps its pid file and command socket in /var/run/chrony,
  # which doesn't exist here (chronyd would exit at once: "Could not open
  # /var/run/chrony/chronyd.pid"), so they go to /run/chrony.  That
  # directory must belong to _chrony, which the service's mkdir does.
  # (chronyc falls back to UDP on 127.0.0.1, so `chronyc tracking` works.)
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

  # what PID 1 gives every service (patches/sixos/0010; upstream: Arizona)
  boot.timezone.__assign = timezone.env;

  # compressed swap in RAM
  targets.zram.__assign = host.services.zram { size-percent = 50; };

  # pam_unix checks the password of a *non-root* caller (e.g. a user running
  # doas, or a screen locker) with the setuid helper `unix_chkpwd`, which
  # nixpkgs' PAM expects at the NixOS path /run/wrappers/bin.  Without it,
  # doas rejects every password.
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

  # /etc/sixos (the clone of sixos-config this machine is built from) belongs
  # to you, not to root.  Then editing the configuration and every git
  # command there -- `pull`, `commit`, `push` -- works as your user, with
  # your own SSH key and ssh-agent.  As root (`doas git pull`) none of that
  # is in reach: doas clears the environment and sets HOME=/root, so ssh
  # finds neither ~/.ssh/id_* nor $SSH_AUTH_SOCK, which is why pulling used
  # to need `doas env SSH_AUTH_SOCK=$SSH_AUTH_SOCK git pull`.
  #
  # Changing the system still takes doas (`sixos-rebuild` asks for it); this
  # only decides who may edit the files it builds from.  That is you, who is
  # in wheel and can become root with doas anyway.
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

  # /etc/ssl -> /run/current-system/etc/ssl, for programs that look for
  # certificates there rather than in $SSL_CERT_FILE (e.g. anything run with
  # doas, which clears the environment), /etc/nix (nix.conf),
  # /etc/gitconfig, /etc/nsswitch.conf (above), and the timezone.
  # Systems installed before these existed get the links when this starts.
  # s6-rc never re-runs a oneshot that is already up, not even one whose
  # script changed, so this used to run at boot only -- /etc/nix survived two
  # switches pointing at a misspelled /run/curent-system.  It is now in
  # etc/redo-on-switch (above), which `sixos-rebuild switch` re-runs, so a
  # wrong link is repaired by the next switch.  By hand, either
  #   doas s6-rc -d change etc-ssl && doas s6-rc -u change etc-ssl
  # or just replace the link
  #   doas ln -sfn /run/current-system/etc/nix /etc/nix
  # The links themselves never need updating: each points into
  # /run/current-system, so its content follows every switch.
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

  # The nix-daemon does the downloading and building for every `nix-build`
  # run as a user, so it -- not the `nix` in $PATH -- decides whether a
  # build works: it runs nix-package (see above).  It is started before
  # /etc/ssl may exist, so tell it where the certificates are.
  targets.nix-daemon.__assign = host.services.nix-daemon {
    package = nix-package;
    options.ssl-cert-file = ca-file;
  };

}

# The console's keymap, which is also the login screen's (the kernel's own is
# us, so that one needs no target)
(lib.optionalAttrs (!keyboard.is-default) {
  targets.console-keymap.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "console-keymap-up" ''
      #!${pkgs.runtimeShell}
      ${desktop-pkgs.busybox}/bin/loadkmap < ${keyboard.keymap}
      true
    '';
  };
})

# sixos runs sshd by default; here only the sshd mixin does
{ targets = t: builtins.removeAttrs t [ "sshd" ]; }
]
