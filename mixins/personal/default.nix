# My taste, in the parts that aren't config files: Helix keys, suggestions and
# colours in zsh, nnn's keys, and how the login screen looks. Nothing here is needed to
# make a machine work.
{ lib, settings, desktop-pkgs, sources, has-mixin, ... }:

let
  p = desktop-pkgs;

  nnn-config = import ../desktop/nnn-config.nix { inherit lib; inherit (p) writeText; };

  zsh-helix-mode = p.callPackage sources.zsh-helix-mode { };
in
[

(lib.optionalAttrs (has-mixin "zsh") {
  sw.__input.paths.__append = [
    zsh-helix-mode
    p.zsh-autosuggestions        # share/zsh/plugins/zsh-autosuggestions/
    p.zsh-syntax-highlighting    # share/zsh-syntax-highlighting/
  ];
})

# a host's own `ly-settings` win over these
(lib.optionalAttrs (has-mixin "desktop") {
  targets.ly.__input.settings = s: {
    animation = "colormix";
    bigclock = "fa";
    blank_box = false;
    box_title = "WELCOME ALEXANDER";
    vi_mode = true;
    doom_top_color = "0x00FF0000";
    doom_middle_color = "0x00FFFF00";
  } // s;

  # a host's own `nnn-settings` win over these; a host's bookmarks and
  # plugins are added to mine
  extra-configuration-links."etc/nnn/config".__assign = nnn-config (lib.recursiveUpdate {
    # a: previews work          d G: details, with git status
    # e: text opens in $EDITOR  U: whose file it is
    # x: says when a long copy is done, and copies selected paths
    options = "adGeUx";

    # trash-restore brings it back
    trash = true;

    # b, then the letter
    bookmarks = {
      d = "~/Documents";
      D = "~/Downloads";
      p = "~/Projects";
      P = "~/Pictures";
      m = "~/Music";
      v = "~/Videos";
      s = "~/sync";
      c = "/etc/sixos";
      t = "~/.local/share/Trash/files";
    };

    # ; then the letter, or Alt and the letter
    plugins = {
      p = "-preview-tui";               # preview, on and off
      o = "fzopen";                     # find a file and open it
      c = "fzcd";                       # find one and go there
      f = "finder";                     # list what matches
      v = "imgview";                    # pictures, here
      D = "dragdrop";                   # drag to a window
      r = "gitroot";                    # top of the repo
      d = "diffs";                      # compare two
      g = "-!git diff";
      l = "-!git log";
      x = "togglex";                    # executable or not
      s = "suedit";                     # edit as root
      k = "chksum";
      R = "rsynccp";
      n = "fixname";
      j = "splitjoin";
      u = "x2sel";                      # select the copied paths
      X = "xdgdefault";                 # open with
      y = "-!wl-copy < \"$nnn\"*";      # copy what's in the file
      w = "-!awww img \"$nnn\"*";       # as the wallpaper
      i = "-!|mediainfo \"$nnn\"";
    };

    # the terminal's own colours, so they follow its theme
    colors = "42631523";
    file-colors = "0b0b04030006050801030508";
  } (settings.nnn-settings or { }));
})

]
