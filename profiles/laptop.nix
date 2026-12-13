# A laptop: the generic default plus the desktop and the programs every
# laptop here has -- including the two pieces of hardware both of them have,
# a touch panel and a fingerprint reader.  What only one laptop has (dev
# tools, art programs) goes in its host file, after this; so does a reader
# that needs a driver of its own (`fingerprint-driver`, slave1).
{ mixins, profiles }:

profiles.common ++ (with mixins; [
  sound          # let PipeWire see the sound cards (not in common: a server has none)
  desktop        # ly + mango, sound, notifications (mako), Iosevka, screenshots ...
  touchscreen    # on-screen keyboard, edge swipes, the corner key, Hexecute
  # firefox        # with DRM for streaming (slave1 uses the helium mixin for that)
  qutebrowser    # with mpv + yt-dlp, GStreamer, spell checking and pdf.js
  apps           # KeePassXC, Discord
  syncthing      # file sync, as you; http://127.0.0.1:8384
  dotfiles       # your helix, foot, mango and mako files (dotfiles/), your ly look
  fingerprint    # log in at ly with a finger (fprintd-enroll first); after dotfiles
])
