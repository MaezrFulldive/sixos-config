# qutebrowser, with mpv and yt-dlp for videos. It can't play DRM streams.
{ desktop-pkgs, ... }:

let
  p = desktop-pkgs;
in
{
  sw.__input.paths.__append = (with p; [
    qutebrowser
    mpv yt-dlp              # videos: `:spawn mpv {url}`, or `;v` hint + mpv
    gst_all_1.gstreamer gst_all_1.gst-plugins-base gst_all_1.gst-plugins-good
    gst_all_1.gst-plugins-bad gst_all_1.gst-plugins-ugly gst_all_1.gst-libav
    hunspell hunspellDicts.en_US    # spell checking for other programs
    nss.tools               # certutil, for importing certificates
  ]);

  # its spell checking: `:set spellcheck.languages '["en-US"]'`
  session-env.QTWEBENGINE_DICTIONARIES_PATH.__assign = p.linkFarm "qtwebengine-dictionaries" {
    "en-US-10-1.bdic" = p.hunspellDictsChromium.en_US;
  };
}
