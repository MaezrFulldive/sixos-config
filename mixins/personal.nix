# My taste, in the parts that aren't config files: Helix keys, suggestions and
# colours in zsh, nnn's keys, and how the login screen looks. Nothing here is needed to
# make a machine work.
{ lib, desktop-pkgs, sources, has-mixin, ... }:

let
  p = desktop-pkgs;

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

  # nnn reads this at every start (desktop/nnn.nix)
  extra-configuration-links."etc/nnn/config".__assign = p.writeText "nnn-config" ''
    # a: previews work          d G: details, with git status
    # e: text opens in $EDITOR  U: whose file it is
    # x: says when a long copy is done, and copies selected paths
    export NNN_OPTS=adGeUx

    # deleting moves to the trash; trash-restore brings it back
    export NNN_TRASH=1

    # b, then the letter
    export NNN_BMS="d:$HOME/Documents;D:$HOME/Downloads;p:$HOME/Projects;P:$HOME/Pictures;m:$HOME/Music;v:$HOME/Videos;s:$HOME/sync;c:/etc/sixos;t:$HOME/.local/share/Trash/files"

    # ; then the letter, or Alt and the letter
    NNN_PLUG='p:-preview-tui'                  # preview, on and off
    NNN_PLUG="$NNN_PLUG;o:fzopen;c:fzcd;f:finder"           # find: open, go there, list
    NNN_PLUG="$NNN_PLUG;v:imgview;D:dragdrop"               # pictures here; drag to a window
    NNN_PLUG="$NNN_PLUG;r:gitroot;d:diffs"                  # top of the repo; compare two
    NNN_PLUG="$NNN_PLUG;g:-!git diff;l:-!git log"
    NNN_PLUG="$NNN_PLUG;x:togglex;s:suedit"                 # executable or not; edit as root
    NNN_PLUG="$NNN_PLUG;k:chksum;R:rsynccp;n:fixname;j:splitjoin"
    NNN_PLUG="$NNN_PLUG;u:x2sel;X:xdgdefault"               # select the copied paths; open with
    NNN_PLUG="$NNN_PLUG"';y:-!wl-copy < "$nnn"*'            # copy what's in the file
    NNN_PLUG="$NNN_PLUG"';w:-!awww img "$nnn"*'             # as the wallpaper
    NNN_PLUG="$NNN_PLUG"';i:-!|mediainfo "$nnn"'
    export NNN_PLUG

    # the terminal's own colours, so they follow its theme
    export NNN_COLORS=42631523
    export NNN_FCOLORS=0b0b04030006050801030508
  '';
})

]
