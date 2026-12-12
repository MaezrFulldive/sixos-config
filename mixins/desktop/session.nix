# The mango session and the programs mango's defaults are made for, used
# by ./default.nix.
#
# What is set up, and where:
#   - mango-session (below) runs the session: environment, a D-Bus session
#     bus, sound (PipeWire), an ssh-agent, `session-commands`, then mango
#   - /etc/mango/config.conf is mango's default config plus one line,
#     `source=/etc/mango/sixos.conf`, which adds the clipboard, screenshot and
#     media keys (sixos-conf below).  Keep that line if you copy the config to
#     ~/.config/mango/, and these keep working and updating.
#   - portals (screen sharing, screenshots, file pickers, secrets), the
#     keyring and mako (notifications; `notify-send hi`, `makoctl dismiss`)
#     start on demand over D-Bus; the files that say which portal
#     does what are in sw/etc/xdg (XDG_CONFIG_DIRS)
{ lib
, desktop-pkgs
, ca-file            # the https certificates
, locale-env         # LANG and the locale data (../base/locale.nix)
, uid                # your user id, for the ssh-agent's socket in /run/user
, session-commands   # the host's extra session programs
, firefox            # the host uses the firefox mixin (the default browser then)
, qutebrowser        # the host uses the qutebrowser mixin
}:

let
  p = desktop-pkgs;
  pk = import ./packages.nix { inherit lib p; };   # mango 0.16.1, hexecute
  dbus = p.dbus;
  sw = "/run/current-system/sw";

  # what opens links: Firefox if it's installed, else qutebrowser
  browser =
    if firefox then { command = "firefox"; desktop-file = "firefox.desktop"; }
    else if qutebrowser then { command = "qutebrowser"; desktop-file = "org.qutebrowser.qutebrowser.desktop"; }
    else null;

  # Set before the session bus starts, so everything it starts on demand
  # (portals, the keyring) gets the same environment.  (ly sets PATH from its
  # own config and doesn't read /etc/profile.)
  session-env = {
    XDG_DATA_DIRS = "${sw}/share";          # .desktop files, icons, D-Bus services
    XDG_CONFIG_DIRS = "${sw}/etc/xdg";      # portal choices, default applications
    XDG_CURRENT_DESKTOP = "mango";
    XDG_SESSION_TYPE = "wayland";
    NIX_XDG_DESKTOP_PORTAL_DIR = "${sw}/share/xdg-desktop-portal/portals";
    GST_PLUGIN_SYSTEM_PATH_1_0 = "${sw}/lib/gstreamer-1.0";
    SSL_CERT_FILE = ca-file;
    NIX_SSL_CERT_FILE = ca-file;
    EDITOR = "vim";
    TERMINAL = "foot";                      # for launchers starting terminal programs
    NIXOS_OZONE_WL = "1";                   # nixpkgs' Electron programs (Discord ...) run on Wayland, not X11
    SSH_AUTH_SOCK = ssh-auth-sock;          # the session's ssh-agent (below)
  } // locale-env // lib.optionalAttrs (browser != null) {
    BROWSER = browser.command;
  };

  # PipeWire, then (once its socket exists) the session manager and the
  # PulseAudio server; all three stop when the session ends.
  #
  # PipeWire finds the sound cards in the udev database the sound mixin
  # writes (mixins/sound.nix), and only the real libudev reads that, so
  # keep libudev-zero out of the way: mango's wrapper puts it first for
  # everything *it* starts, which would leave the session silent.
  sixos-audio = p.writeShellScript "sixos-audio" ''
    unset LD_LIBRARY_PATH
    trap 'kill $(jobs -p) 2>/dev/null' EXIT TERM INT
    ${p.pipewire}/bin/pipewire &
    for _ in $(seq 50); do
      [ -S "$XDG_RUNTIME_DIR/pipewire-0" ] && break
      sleep 0.1
    done
    ${p.wireplumber}/bin/wireplumber &
    ${p.pipewire}/bin/pipewire-pulse &
    wait
  '';

  # One ssh-agent for the whole session, on a socket whose path never
  # changes, so every terminal, editor and git finds the same one -- no
  # `eval "$(ssh-agent -s)"` in each shell, each one leaving another agent
  # behind, and no SSH_AUTH_SOCK to pass around by hand.  It is started when
  # you log in and killed when mango exits.  (/run/user/<uid> is made by the
  # run-user target in ./default.nix.)
  ssh-auth-sock = "/run/user/${uid}/ssh-agent";

  sixos-ssh-agent = p.writeShellScript "sixos-ssh-agent" ''
    rm -f "$SSH_AUTH_SOCK"
    ${p.openssh}/bin/ssh-agent -D -a "$SSH_AUTH_SOCK" &
    agent=$!
    for _ in $(seq 50); do
      [ -S "$SSH_AUTH_SOCK" ] && break
      sleep 0.1
    done
    # Load the keys that need no passphrase.  ssh-add would ask for one, on
    # a terminal it hasn't got, so it is told there is no askpass program
    # and given no stdin: a key with a passphrase is left out, and whatever
    # first needs it asks for it (`ssh-add ~/.ssh/<key>` puts it in the
    # agent for the rest of the session).
    for key in "$HOME"/.ssh/id_*; do
      case "$key" in *.pub | *-cert.pub) continue ;; esac
      [ -f "$key" ] || continue
      SSH_ASKPASS_REQUIRE=never ${p.openssh}/bin/ssh-add "$key" \
        </dev/null >/dev/null 2>&1 || true
    done
    wait $agent
  '';

  # ly starts the session's `Exec=` command, which is changed from `mango` to
  # `mango-session`.  There is no systemd/logind to provide a session bus or
  # user services, so this does it: everything started here runs as you and
  # is stopped when mango exits.
  mango-session = p.writeShellScript "mango-session" ''
    ${lib.concatStrings (lib.mapAttrsToList (k: v: "export ${k}=${lib.escapeShellArg v}\n") session-env)}
    if [ -z "''${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
      exec ${dbus}/bin/dbus-run-session \
        --dbus-daemon=${dbus}/bin/dbus-daemon \
        --config-file=${dbus}/share/dbus-1/session.conf -- "$0" "$@"
    fi
    ${sixos-audio} &
    ${sixos-ssh-agent} &
    ${lib.concatMapStrings (cmd: "${cmd} &\n") session-commands}
    @out@/bin/mango "$@"
    status=$?
    # shellcheck disable=SC2046
    kill $(jobs -p) 2>/dev/null
    exit $status
  '';

  # sixos has no udevd (it uses mdevd), and nixpkgs' libinput/wlroots are
  # linked against systemd's libudev, which only reports devices that udevd
  # has processed, so mango would find no keyboard or mouse.  libudev-zero is
  # a drop-in libudev for exactly this situation (mdevd runs with `-O 4` to
  # rebroadcast hotplug events for it).  LD_LIBRARY_PATH overrides the
  # libraries' RUNPATH, so no rebuild is needed; programs started from mango
  # inherit it.
  mango = p.symlinkJoin {
    name = "mango-with-libudev-zero";
    paths = [ pk.mangowc ];
    nativeBuildInputs = [ p.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/mango \
        --prefix LD_LIBRARY_PATH : ${p.libudev-zero}/lib
      substitute ${mango-session} $out/bin/mango-session --subst-var out
      chmod +x $out/bin/mango-session
      for f in $out/share/wayland-sessions/*.desktop; do
        sed 's|^Exec=mango$|Exec=mango-session|' "$(readlink -f "$f")" > "$f.new"
        mv "$f.new" "$f"
      done
    '';
  };

  # What a gesture does.  Hexecute runs its commands with `sh -c`, and lisgd
  # cuts its command at the first comma, so both call this: it is also the
  # name to teach Hexecute (`hexecute --learn "sixos-gesture keyboard"`, or
  # sixos-hexecute-learn).
  #
  # The flock keeps a second Hexecute from opening over the first.  It needs
  # -o (close the lock's fd before exec): Hexecute starts what a shape asks
  # for and exits, but that program inherits the fd, and a flock lives on the
  # open file, not the process.  Without -o, drawing the shape for a terminal
  # left the lock held for as long as the terminal stayed open, and every
  # later swipe from the top did nothing at all.
  sixos-gesture = p.writeShellApplication {
    name = "sixos-gesture";
    runtimeInputs = with p; [ procps util-linux wireplumber ] ++ [ pk.hexecute pk.mangowc ];
    text = ''
      case "''${1:-}" in
        workspace-left)  mmsg dispatch viewtoleft,0 ;;
        workspace-right) mmsg dispatch viewtoright,0 ;;
        overview)        mmsg dispatch toggleoverview ;;
        resize)          mmsg dispatch moveresize,curresize ;;
        hexecute)        flock -n -o "$XDG_RUNTIME_DIR/hexecute.lock" hexecute ;;
        keyboard)        pkill -RTMIN -x wvkbd-mobintl ;;
        volume-up)       wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+ ;;
        volume-down)     wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%- ;;
        mute)            wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle ;;
        *) echo "usage: sixos-gesture workspace-left|workspace-right|overview|resize|hexecute|keyboard|volume-up|volume-down|mute" >&2; exit 2 ;;
      esac
    '';
  };

  # Started by mango (exec-once, so it has mango's environment): the
  # on-screen keyboard (hidden; `sixos-gesture keyboard` shows and hides it),
  # sixos-corner for the top-left corner, and, for each touchscreen, lisgd
  # with the edge swipes:
  #   in from the right   next workspace      in from the left   previous
  #   in from the bottom  overview
  # A touchscreen is an input device that is "direct" (a screen, not a pad),
  # reports multitouch positions, and isn't a pen.
  sixos-touch = p.writeShellApplication {
    name = "sixos-touch";
    # wl-clipboard and wtype are what sixos-corner's copy and paste run
    runtimeInputs = with p; [ lisgd procps coreutils wl-clipboard wtype ]
      ++ [ pk.wvkbd pk.sixos-corner sixos-gesture ];
    text = ''
      # a previous session's, if mango was killed
      pkill -x lisgd || true
      pkill -x wvkbd-mobintl || true
      pkill -x sixos-corner || true

      # The screen is 1097 logical pixels wide (1920 at the 1.75 scale
      # mango gives the panel).  165 either side leaves 767 for the
      # keyboard, and its landscape layer is 13 keys wide, so a key comes
      # out 59 wide; 240 of height over 4 rows makes them 60 tall, near
      # enough square.  Full width would be 84 by 75, the wide flat keys.
      wvkbd-mobintl --hidden --side-margin 165 -L 240 --fn "Iosevka 18" &

      # The touchpad: a pointer that is not a screen and reports multitouch
      # positions.  sixos-corner watches its top-left corner, nothing else.
      pad=
      for ev in /sys/class/input/event*; do
        d=$ev/device
        [ -r "$d/properties" ] && [ -r "$d/capabilities/abs" ] || continue
        props=$(cat "$d/properties")
        abs=$(cat "$d/capabilities/abs")
        # INPUT_PROP_POINTER is bit 0, INPUT_PROP_DIRECT is bit 1
        (( (0x$props & 1) != 0 )) || continue
        (( (0x$props & 2) == 0 )) || continue
        (( ((0x''${abs##* } >> 53) & 1) == 1 )) || continue
        pad=/dev/input/$(basename "$ev")
        break
      done

      for ev in /sys/class/input/event*; do
        d=$ev/device
        [ -r "$d/properties" ] && [ -r "$d/capabilities/abs" ] && [ -r "$d/capabilities/key" ] || continue
        props=$(cat "$d/properties")
        abs=$(cat "$d/capabilities/abs")
        read -ra key <<< "$(cat "$d/capabilities/key")"
        # INPUT_PROP_DIRECT is bit 1; ABS_MT_POSITION_X is bit 53 (the last word)
        (( (0x$props & 2) != 0 )) || continue
        (( ((0x''${abs##* } >> 53) & 1) == 1 )) || continue
        # BTN_TOOL_PEN is bit 320: bit 0 of the sixth word from the right
        n=''${#key[@]}
        if (( n > 5 )) && (( (0x''${key[n-6]} & 1) == 1 )); then continue; fi

        # one corner is enough, however many touchscreens there are
        if [ -z "''${corner:-}" ]; then
          corner=yes
          if [ -n "$pad" ]; then
            sixos-corner -d "/dev/input/$(basename "$ev")" -s 44 -p "$pad" &
          else
            sixos-corner -d "/dev/input/$(basename "$ev")" -s 44 &
          fi
        fi

        lisgd -d "/dev/input/$(basename "$ev")" \
          -g "1,RL,R,*,R,sixos-gesture workspace-right" \
          -g "1,LR,L,*,R,sixos-gesture workspace-left" \
          -g "1,DU,B,*,R,sixos-gesture overview" &
      done
      wait
    '';
  };

  # Teach Hexecute the shapes for sixos-gesture's commands: it opens once per
  # command; draw its shape three times.  They are saved in
  # ~/.config/hexecute/gestures.json (a file of yours: copy it into
  # dotfiles/ of sixos-config to keep it with the rest).
  sixos-hexecute-learn = p.writeShellApplication {
    name = "sixos-hexecute-learn";
    runtimeInputs = [ pk.hexecute sixos-gesture ];
    text = ''
      if [ $# -eq 0 ]; then
        set -- keyboard overview workspace-left workspace-right volume-up volume-down mute
      fi
      for g in "$@"; do
        echo "Draw the shape for '$g' three times."
        hexecute --learn "sixos-gesture $g"
      done
      hexecute --list
    '';
  };

  # Print: freeze the screen, select an area, annotate it in satty (saved to
  # ~/Pictures/Screenshots, Ctrl+C copies)
  sixos-screenshot = p.writeShellApplication {
    name = "sixos-screenshot";
    runtimeInputs = with p; [ grim slurp wayfreeze satty wl-clipboard coreutils procps ];
    text = ''
      dir=''${XDG_PICTURES_DIR:-$HOME/Pictures}/Screenshots
      mkdir -p "$dir"
      tmp=$(mktemp /tmp/screenshot.XXXXXX)
      trap 'rm -f "$tmp"' EXIT
      # wayfreeze shows a still image of the screen while slurp selects
      wayfreeze --hide-cursor \
        --after-freeze-cmd "grim -g \"\$(slurp)\" '$tmp'; pkill -x wayfreeze" || true
      [ -s "$tmp" ] || exit 0    # selection cancelled with Escape
      satty --filename "$tmp" \
        --output-filename "$dir/$(date +%Y-%m-%d_%H-%M-%S).png" \
        --copy-command wl-copy --early-exit
    '';
  };

  sixos-conf = p.writeText "mango-sixos.conf" ''
    # Added by sixos-config (mixins/desktop), through the `source=` line at
    # the end of /etc/mango/config.conf.

    # let portals (started on demand over D-Bus) find the compositor
    exec-once=dbus-update-activation-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE
    # keep the clipboard when the program it was copied from closes ...
    exec-once=wl-clip-persist --clipboard regular
    # ... and remember it: Super+V picks an older entry
    exec-once=wl-paste --type text --watch cliphist store
    exec-once=wl-paste --type image --watch cliphist store
    bind=SUPER,v,spawn_shell,cliphist list | rofi -dmenu -p clipboard | cliphist decode | wl-copy

    # Print: select an area and annotate it; Shift+Print: the whole screen,
    # to the clipboard
    bind=NONE,Print,spawn,sixos-screenshot
    bind=SHIFT,Print,spawn_shell,grim - | wl-copy

    # the touchscreen: taps become clicks in programs that don't take touch;
    # the keyboard and the edge swipes start with mango (sixos-touch above)
    touch_enable=1
    touch_enable_mouse_emulation=1
    exec-once=sixos-touch

    # Four fingers on the touchpad do what the touchscreen's edge swipes do.
    # The direction is the one the fingers move, so it matches the screen:
    # pushing the workspaces left brings the one on the right.
    gesturebind=NONE,left,4,viewtoright,0
    gesturebind=NONE,right,4,viewtoleft,0
    gesturebind=NONE,up,4,toggleoverview

    # volume and brightness keys
    bind=NONE,XF86AudioRaiseVolume,spawn,wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+
    bind=NONE,XF86AudioLowerVolume,spawn,wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-
    bind=NONE,XF86AudioMute,spawn,wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle
    bind=NONE,XF86AudioMicMute,spawn,wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle
    bind=NONE,XF86MonBrightnessUp,spawn,brightnessctl set 5%+
    bind=NONE,XF86MonBrightnessDown,spawn,brightnessctl set 5%-
  '';

  mango-config = p.runCommand "mango-config.conf" { } ''
    cat ${pk.mangowc.src}/assets/config.conf > $out
    printf '\n# clipboard, screenshots, media keys (sixos-config: mixins/desktop)\nsource=/etc/mango/sixos.conf\n' >> $out
  '';

  # sw/etc/xdg: which portal implements what, and default applications
  xdg-config = p.linkFarm "sixos-xdg-config" ({
    # mango's own mango-portals.conf, plus the keyring for secrets
    "etc/xdg/xdg-desktop-portal/mango-portals.conf" = p.writeText "mango-portals.conf" ''
      [preferred]
      default=gtk
      org.freedesktop.impl.portal.ScreenCast=wlr
      org.freedesktop.impl.portal.Screenshot=wlr
      org.freedesktop.impl.portal.Inhibit=none
      org.freedesktop.impl.portal.Secret=gnome-keyring
    '';
  } // lib.optionalAttrs (browser != null) {
    "etc/xdg/mimeapps.list" = p.writeText "mimeapps.list" (''
      [Default Applications]
      x-scheme-handler/http=${browser.desktop-file}
      x-scheme-handler/https=${browser.desktop-file}
      text/html=${browser.desktop-file}
      application/xhtml+xml=${browser.desktop-file}
      application/pdf=${browser.desktop-file}
    '' + lib.optionalString qutebrowser ''
      video/mp4=mpv.desktop
      video/webm=mpv.desktop
      video/x-matroska=mpv.desktop
      audio/mpeg=mpv.desktop
      audio/flac=mpv.desktop
      audio/ogg=mpv.desktop
    '');
  });

in
{
  inherit mango-config sixos-conf;

  packages = [
    xdg-config      # first: its mango-portals.conf wins over mango's own
    mango
    sixos-screenshot
    sixos-gesture sixos-touch sixos-hexecute-learn
    pk.hexecute pk.wvkbd    # shapes, on-screen keyboard (see sixos-touch)
    pk.sixos-corner         # the top-left corner  (see sixos-touch)
  ] ++ (with p; [
    lisgd                   # edge swipes (see sixos-touch)
    foot                    # terminal   (Alt+Return)
    rofi                    # launcher   (Alt+Space)
    mesa                    # GPU drivers
    xdg-desktop-portal xdg-desktop-portal-wlr xdg-desktop-portal-gtk
    pipewire wireplumber    # sound; `wpctl status` shows the devices
    wl-clipboard            # wl-copy, wl-paste
    mako libnotify          # notifications (started by the first one), notify-send
    cliphist wl-clip-persist
    gnome-keyring gcr_4 libsecret   # passwords for programs; gcr asks for the keyring password
    grim slurp wayfreeze satty      # screenshots
    wev                     # shows key and mouse events (for writing bindings)
    dbus                    # dbus-update-activation-environment
    xdg-utils               # xdg-open
    brightnessctl
    adwaita-icon-theme hicolor-icon-theme
  ]);
}
