# qutebrowser (needs the desktop mixin), with mpv + yt-dlp for videos,
# GStreamer, spell checking and its PDF viewer.  The default browser if
# there is no Firefox.  It can't play DRM-protected streams.
{ desktop-pkgs, ... }:

let
  p = desktop-pkgs;

  # qutebrowser with spell-checking dictionaries (turn them on with
  # `:set spellcheck.languages '["en-US"]'`).  Its PDF viewer (pdf.js) and ad
  # blocker are already part of nixpkgs' qutebrowser.
  qutebrowser = p.symlinkJoin {
    name = "qutebrowser-with-dictionaries";
    paths = [ p.qutebrowser ];
    nativeBuildInputs = [ p.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/qutebrowser \
        --set-default QTWEBENGINE_DICTIONARIES_PATH ${p.linkFarm "qtwebengine-dictionaries" {
          "en-US-10-1.bdic" = p.hunspellDictsChromium.en_US;
        }}
    '';
  };
in
{
  sw.__input.paths.__append = [ qutebrowser ] ++ (with p; [
    mpv yt-dlp              # videos: `:spawn mpv {url}`, or `;v` hint + mpv
    gst_all_1.gstreamer gst_all_1.gst-plugins-base gst_all_1.gst-plugins-good
    gst_all_1.gst-plugins-bad gst_all_1.gst-plugins-ugly gst_all_1.gst-libav
    hunspell hunspellDicts.en_US    # spell checking for other programs
    nss.tools               # certutil, for importing certificates
  ]);
}
