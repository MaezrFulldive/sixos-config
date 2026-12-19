# nnn, the file manager, with what nixpkgs leaves out: icons, a git column,
# its plugins, and the programs those plugins run. The terminal, the "Files"
# menu entry and the file dialogs all use this one.
#
# nnn has no config file, only variables. `env` is the system's choice; they
# go into the session's environment (./default.nix), next to what
# `nnn-settings` (./nnn-config.nix) adds. Your own: `export` them in ~/.zshrc.
{ lib, p }:

let
  nnn = (p.nnn.override {
    withNerdIcons = true;
    extraMakeFlags = [ "O_GITSTATUS=1" ];
  }).overrideAttrs (old: {
    # nnn 5.3 crashes on P (the preview inside nnn): it forgets to make room
    # for the / in the path. When this stops applying, it's fixed upstream.
    postPatch = (old.postPatch or "") + ''
      substituteInPlace src/nnn.c --replace-fail \
        'xstrlen(utils[UTIL_NPREVIEW]) + 1)' 'xstrlen(utils[UTIL_NPREVIEW]) + 2)'
    '';
    # Upstream makes a video's thumbnail in the background and doesn't wait,
    # so the first look at a video shows nothing. And `file` no longer says
    # which files are fonts.
    postInstall = old.postInstall + ''
      substituteInPlace $out/share/plugins/preview-tui \
        --replace-fail 'video) video_preview "$1" "$2" "$3" && return ;;' \
          'video) ffmpegthumbnailer -m -s0 -i "$3" -o "$NNN_PREVIEWDIR/$3.jpg" ;;' \
        --replace-fail 'epub) generate_preview "$cols"' \
          'ttf|ttc|otf) generate_preview "$cols" "$lines" "$1" "font" ;;
              epub) generate_preview "$cols"'
      rm $out/share/applications/nnn.desktop    # session.nix's sixos-files.desktop replaces it
    '';
  });
in
{
  package = nnn;

  # The plugins are written for the GNU tools, so these go before busybox in
  # PATH (./default.nix): on a desktop, `ls` and `sed` are GNU's. Not bash:
  # the system has one, and its bin/sh would win over busybox's.
  tools = with p; [
    coreutils findutils gnugrep gnused gawk diffutils procps ncurses util-linux
    less man-db git rsync
    fzf fd ripgrep                          # searching
    trash-cli
    atool gnutar gzip bzip2 xz zstd zip unzip p7zip cpio   # archives
    (writeShellScriptBin "unrar" ''exec ${unrar-free}/bin/unrar-free "$@"'')
    archivemount sshfs rclone               # folders that aren't on this disk
    wl-clipboard libnotify dragon-drop imv
    # what the preview shows things with
    bat tree jq glow w3m file mediainfo
    chafa imagemagick librsvg ffmpeg-headless ffmpegthumbnailer
    poppler-utils djvulibre gnome-epub-thumbnailer fontpreview
  ];

  env = {
    # The preview opens next to nnn, in its own window (session.nix keeps the
    # focus in nnn). Inside tmux it's a split instead.
    NNN_TERMINAL = "${p.foot}/bin/foot --app-id=nnn-preview --title=preview";
    NNN_PREVIEWIMGPROG = "chafa";
    NNN_OPTS = "a";      # without it there is no preview
    NNN_ARCHIVE = "\\.(7z|bz2|cpio|gz|jar|rar|tar|tbz2?|tgz|txz|tzst|xz|zip|zst)$";
    NNN_PLUG = "p:preview-tui;f:finder;o:fzopen;c:fzcd";
  };

  # nnn only looks for plugins in ~/.config/nnn/plugins. The session links
  # them there when you log in, and leaves it alone once it has your own.
  link-plugins = ''
    nnn_dir=''${XDG_CONFIG_HOME:-$HOME/.config}/nnn
    case $(${p.coreutils}/bin/readlink "$nnn_dir/plugins") in
      ${nnn}/*) ;;
      /nix/store/*) ${p.coreutils}/bin/ln -sfn ${nnn}/share/plugins "$nnn_dir/plugins" ;;
      *)
        ${p.coreutils}/bin/mkdir -p "$nnn_dir"
        [ -L "$nnn_dir/plugins" ] || ${p.coreutils}/bin/rmdir "$nnn_dir/plugins" 2>/dev/null
        [ -e "$nnn_dir/plugins" ] || ${p.coreutils}/bin/ln -sfn ${nnn}/share/plugins "$nnn_dir/plugins"
        ;;
    esac
  '';
}
