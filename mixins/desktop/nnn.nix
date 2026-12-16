# nnn, the file manager, with what nixpkgs leaves out: icons, a git column,
# its plugins where it looks for them, and the programs those plugins run.
# The terminal, the "Files" menu entry and the file dialogs all use this one.
#
# nnn has no config file, only variables. So this reads two, if they exist:
# the system's etc/nnn/config (mine is in ../personal.nix), then your own
# ~/.config/nnn/config. Both are sh: `export NNN_BMS="d:$HOME/Documents"`.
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
    '';
  });

  # The plugins are written for the GNU tools, and the system's are busybox.
  tools = with p; [
    coreutils findutils gnugrep gnused gawk diffutils procps ncurses util-linux
    bashInteractive less man-db git rsync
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

  setup = p.writeText "nnn-setup" ''
    # makeWrapper's script stops at the first error; a config may have some
    set +e

    # The preview opens next to nnn, in its own window (session.nix keeps the
    # focus in nnn). Inside tmux it's a split instead.
    export NNN_TERMINAL='${p.foot}/bin/foot --app-id=nnn-preview --title=preview'
    export NNN_PREVIEWIMGPROG=chafa
    export NNN_OPTS=a    # without it there is no preview
    export NNN_ARCHIVE='\.(7z|bz2|cpio|gz|jar|rar|tar|tbz2?|tgz|txz|tzst|xz|zip|zst)$'
    export NNN_PLUG='p:preview-tui;f:finder;o:fzopen;c:fzcd'

    # nnn only looks for plugins here. Leave it alone once it has your own.
    nnn_dir=''${XDG_CONFIG_HOME:-$HOME/.config}/nnn
    case $(readlink "$nnn_dir/plugins") in
      ${nnn}/*) ;;
      /nix/store/*) ln -sfn ${nnn}/share/plugins "$nnn_dir/plugins" ;;
      *)
        mkdir -p "$nnn_dir"
        [ -L "$nnn_dir/plugins" ] || rmdir "$nnn_dir/plugins" 2>/dev/null
        [ -e "$nnn_dir/plugins" ] || ln -sfn ${nnn}/share/plugins "$nnn_dir/plugins"
        ;;
    esac

    for nnn_config in /run/current-system/etc/nnn/config "$nnn_dir/config"; do
      [ ! -r "$nnn_config" ] || . "$nnn_config"
    done
    unset nnn_dir nnn_config
  '';
in
p.symlinkJoin {
  name = "nnn-with-plugins-${nnn.version}";
  paths = [ nnn ];
  nativeBuildInputs = [ p.makeWrapper ];
  # /run/wrappers/bin has fusermount3, to unmount with
  postBuild = ''
    wrapProgram $out/bin/nnn \
      --prefix PATH : ${lib.makeBinPath tools}:/run/wrappers/bin \
      --run '. ${setup}'
    rm $out/share/applications/nnn.desktop    # sixos-files.desktop replaces it
  '';
  meta.mainProgram = "nnn";
}
