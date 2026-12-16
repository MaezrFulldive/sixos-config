# qutebrowser, with mpv and yt-dlp for videos. It can't play DRM streams.
{ desktop-pkgs, ... }:

let
  p = desktop-pkgs;

  # with spell checking: `:set spellcheck.languages '["en-US"]'`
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
