# A laptop: the generic default plus the desktop and the programs every
# laptop here has.  What only one laptop has (dev tools, art programs, the
# fingerprint reader) goes in its host file, after this.
{ mixins, profiles }:

profiles.common ++ (with mixins; [
  sound          # let PipeWire see the sound cards (not in common: a server has none)
  desktop        # ly + mango, sound, notifications (mako), Iosevka, screenshots ...
  # firefox        # with DRM for streaming
  qutebrowser    # with mpv + yt-dlp, GStreamer, spell checking and pdf.js
  apps           # KeePassXC, Discord
  syncthing      # file sync, as you; http://127.0.0.1:8384
  dotfiles       # your helix, foot, mango and mako files (dotfiles/), your ly look
])
