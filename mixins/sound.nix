# Sound: the one thing PipeWire needs that sixos doesn't provide.
#
# PipeWire looks for sound cards through libudev, and skips every card that
# doesn't carry a `SOUND_INITIALIZED` property (`get_card_nr` in
# spa/plugins/alsa/alsa-udev.c).  On other distributions udev's own rule
# sets it once the card's subdevices exist (78-sound-card.rules); sixos has
# mdevd and no udevd, so nothing ever sets it, every card is skipped, and
# `wpctl status` lists no Audio Devices at all -- only a "Dummy Output"
# sink, which plays into nothing.  That is what makes sound silent here,
# not a missing driver or a permission: /dev/snd is already there and
# already readable by `_audio` (mixins/base).
#
# libudev-zero, which the rest of the desktop uses to enumerate devices
# (docs/services.md), is no help for this: it lists only devices that have
# a device node, and an ALSA *card* has none -- its subdevices do.  With it
# PipeWire sees no cards either.
#
# libudev reads a device's properties from the udev database as well as
# from sysfs, so writing the property there is the whole fix.  PipeWire,
# WirePlumber and pipewire-pulse then behave exactly as they do on NixOS:
# real sinks and sources, the card's profiles (speakers, headphones,
# HDMI), its routes, and its hardware mixer (so the volume keys move the
# card's own volume, not a software one).
#
# The programs themselves come with the desktop mixin, which also starts
# them with your session (mixins/desktop/session.nix); this mixin is the
# system-level half, and belongs on any machine with a sound card.
#
# A card plugged in *during* a session still isn't picked up: PipeWire
# would need a udev hotplug event for it, and mdevd's rebroadcast isn't
# one (it is the kernel's own format, for libudev-zero).  Log out and back
# in and the new card is there.
#
# Settings (hosts/<name>.nix):
#   ignored-sound-cards   cards to keep out of the sound graph, named as
#                         /proc/asound/<card>/id does (`cat
#                         /proc/asound/cards` lists them).  The PC speaker
#                         ("pcsp") is ignored by default: it is a real ALSA
#                         card, and without this it turns up as a second
#                         sink that beeps.
{ lib, settings, host, pkgs, ... }:

let
  ignored = settings.ignored-sound-cards or [ "pcsp" ];
  bb = "${pkgs.busybox}/bin";
in
{
  # A realtime audio thread (JACK's, PipeWire's, Septabee's own) needs
  # SCHED_FIFO/SCHED_RR, which the kernel grants either to CAP_SYS_NICE or
  # to a process whose RLIMIT_RTPRIO is non-zero; mlock()ing audio buffers
  # against being swapped out similarly needs RLIMIT_MEMLOCK raised from
  # its 8 MiB default. `setcap` on a program's own binary looks like the
  # fix, but doesn't reach anything that runs sandboxed through bubblewrap
  # (every buildFHSEnv package, Septabee included): an unprivileged bwrap
  # has to make its own user namespace to get the mount namespace it needs,
  # and the kernel's price for that is PR_SET_NO_NEW_PRIVS, which makes file
  # capabilities on whatever bwrap execs inert. Rlimits aren't file
  # capabilities -- they're inherited across exec and namespaces exactly
  # like any other process attribute -- so raising them on the *session*,
  # before Septabee or anything else is even launched, is what actually
  # reaches a sandboxed program. pam_limits.so (mixins/base/pam-unix.nix,
  # mixins/fingerprint.nix) is what applies this file at login.
  #
  # Writing this file is only half of it: pam_limits has to be pointed at
  # it with `conf=`, because nixpkgs' PAM looks for limits.conf inside its
  # own store path by default and finds nixpkgs' stock empty one there.
  # That failure is completely silent -- an empty file is not an error --
  # so the symptom is this mixin and the PAM stacks both looking correct
  # while `ulimit -r` stays 0 and Septabee still can't take a realtime
  # thread. Check with `grep 'realtime priority' /proc/$$/limits` in a
  # fresh login, not by reading the config.
  #
  # This replaces the empty default mixins/base writes (which is there so
  # that `required` + `conf=` can't lock a soundless host out).
  #
  # `rtprio` is 99, the kernel's highest realtime priority
  # (sched_get_priority_max(SCHED_FIFO)), and not the 95 that limits.conf
  # examples usually show. A program does not have to settle for the
  # ceiling it is given: Septabee's check runs `septabee-sounds
  # --realtime-poke`, which calls
  #
  #   prlimit64(0, RLIMIT_RTPRIO, {rlim_cur=99, rlim_max=99})
  #
  # and reports "Realtime threads aren't allowed" when that fails. With the
  # ceiling at 95 it does fail, with EPERM: raising a *hard* limit needs
  # CAP_SYS_RESOURCE, which is the other half of the `setcap
  # cap_sys_nice,cap_sys_resource` that Septabee suggests and which cannot
  # work here (see above). At 99 the same call asks for the hard limit it
  # already has, and lowering-or-keeping a hard limit needs no privilege at
  # all, so it succeeds. Note this is not about whether a realtime thread
  # can be *created*: `sched_setscheduler(SCHED_FIFO, 83)` already
  # succeeded at 95. Only the poke failed, and the poke is what the setup
  # screen reports. 99 is also what Fedora's and Ubuntu Studio's audio
  # limits use, and nothing can ask for more.
  extra-configuration-links."etc/security/limits.conf".__assign = pkgs.writeText "limits-audio" ''
    @_audio   -  rtprio     99
    @_audio   -  memlock    unlimited
  '';

  # Tell libudev that the sound cards are ready, so PipeWire will use them.
  targets.sound-cards.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "sound-cards-up" ''
      #!${pkgs.runtimeShell}
      # mdevd loads the sound drivers during coldplug, and a card can
      # appear a moment after that finishes (as the backlight does).
      for _ in $(${bb}/seq 100); do
        [ -e /sys/class/sound ] && [ -n "$(${bb}/ls /sys/class/sound | ${bb}/grep '^card')" ] && break
        ${bb}/sleep 0.1
      done

      ${bb}/mkdir -p /run/udev/data

      for dir in /sys/class/sound/card*; do
        [ -d "$dir" ] || continue
        card=''${dir##*/}                        # card0, card1 ...
        id=$(${bb}/cat "$dir/id" 2>/dev/null)

        skip=
        ${lib.optionalString (ignored != [ ]) ''for i in ${lib.escapeShellArgs ignored}; do [ "$id" = "$i" ] && skip=yes; done''}

        # A device with no device node -- which is what a card is -- is
        # "+<subsystem>:<name>" in the database.
        if [ -n "$skip" ]; then
          # ACP_IGNORE is PipeWire's own "leave this card alone"
          printf 'I:1\nE:ACP_IGNORE=1\n' > "/run/udev/data/+sound:$card"
        else
          printf 'I:1\nE:SOUND_INITIALIZED=1\n' > "/run/udev/data/+sound:$card"
        fi
      done

      # a oneshot must never fail (docs/services.md)
      true
    '';
    passthru.after = [ host.targets.global.coldplug ];
  };
}
