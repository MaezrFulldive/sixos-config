# Makes the sound cards visible to PipeWire. PipeWire ignores any card that
# udev hasn't marked as ready. There's no udev here, so without this you get
# only a "Dummy Output" and silence. This writes the mark itself. (The desktop
# mixin starts PipeWire.)
# A card you plug in while logged in appears after you log out and in again.
# Setting: ignored-sound-cards, names from /proc/asound/cards (default [
# "pcsp" ], the PC speaker)
{ lib, settings, host, pkgs, ... }:

let
  ignored = settings.ignored-sound-cards or [ "pcsp" ];
  bb = "${pkgs.busybox}/bin";
in
{
  # Let audio programs ask for realtime priority. These limits also work
  # inside sandboxes, where `setcap` doesn't. It has to be 99: Septabee asks
  # for exactly the maximum. To check, log in again and run `ulimit -r`.
  extra-configuration-links."etc/security/limits.conf".__assign = pkgs.writeText "limits-audio" ''
    @_audio   -  rtprio     99
    @_audio   -  memlock    unlimited
  '';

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
