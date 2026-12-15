# A laptop with a desktop. Only what makes it work; my own configuration is in
# profiles.personal.
{ mixins, profiles }:

profiles.common ++ (with mixins; [
  sound          # let PipeWire see the sound cards (not in common: a server has none)
  desktop        # ly + mango, sound, notifications (mako), Iosevka, screenshots ...
  touchscreen    # on-screen keyboard, edge swipes, the corner key, Hexecute
  qutebrowser    # with mpv + yt-dlp, GStreamer, spell checking and pdf.js
  apps           # KeePassXC
  syncthing      # file sync, as you; http://127.0.0.1:8384
  fingerprint    # log in at ly with a finger (fprintd-enroll first)
])
