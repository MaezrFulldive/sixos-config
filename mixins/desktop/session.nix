# The mango session and the programs mango's defaults are made for, used
# by ./default.nix.
#
# What is set up, and where:
#   - mango-session (below) runs the session: environment, a D-Bus session
#     bus, sound (PipeWire), an ssh-agent, `session-commands`, then mango
#   - /etc/mango/config.conf is mango's default config plus one line,
#     `source=/etc/mango/sixos.conf`, which adds the clipboard, screenshot and
#     media keys (sixos-conf below), one more `source=` line for
#     /etc/mango/menu.conf (the menu's keys, mixins/desktop/menu), and, on a
#     host with the touchscreen mixin, one for /etc/mango/touchscreen.conf.
#     Keep that line if you copy the config to ~/.config/mango/, and all of
#     this keeps working and updating.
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
, helium             # the host uses the helium mixin (the default browser then)
, firefox            # the host uses the firefox mixin (the default browser if there is no Helium)
, qutebrowser        # the host uses the qutebrowser mixin
, touchscreen        # the host uses the touchscreen mixin (mixins/touchscreen)
}:

let
  p = desktop-pkgs;
  pk = import ./packages.nix { inherit lib p; };   # mango 0.16.1
  dbus = p.dbus;
  sw = "/run/current-system/sw";

  # what opens links: Helium if it's installed, else Firefox, else qutebrowser
  browser =
    if helium then { command = "helium"; desktop-file = "helium.desktop"; }
    else if firefox then { command = "firefox"; desktop-file = "firefox.desktop"; }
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

  sixos-conf = p.writeText "mango-sixos.conf" (''
    # Added by sixos-config (mixins/desktop), through the `source=` line at
    # the end of /etc/mango/config.conf.

    # let portals (started on demand over D-Bus) find the compositor
    exec-once=dbus-update-activation-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE
    # keep the clipboard when the program it was copied from closes ...
    exec-once=wl-clip-persist --clipboard regular
    # ... and remember it: `sixos-clipboard` (Super+V, in menu.conf below)
    # picks an older entry
    exec-once=wl-paste --type text --watch cliphist store
    exec-once=wl-paste --type image --watch cliphist store

    # The menu and everything made of it -- the launcher, emoji, passwords,
    # the window layouts, lock/log out/power off, the power profiles -- with
    # their keys.  The file is mixins/desktop/menu's; this line is how your
    # own ~/.config/mango/config.conf reaches it too, since that `source=`s
    # this file (and a bind of yours after that line still wins).
    source=/etc/mango/menu.conf

    # Print: select an area and annotate it; Shift+Print: the whole screen,
    # to the clipboard
    bind=NONE,Print,spawn,sixos-screenshot
    bind=SHIFT,Print,spawn_shell,grim - | wl-copy

    # Four fingers on the touchpad switch workspaces and open the overview.
    # The direction is the one the fingers move, so it matches the screen:
    # pushing the workspaces left brings the one on the right.  (The
    # touchscreen's edge swipes do the same, from mixins/touchscreen.)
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
  '' + lib.optionalString touchscreen ''

    # The touchscreen: the on-screen keyboard, the top-left corner key, the
    # edge swipes, and the two `touch_*` settings they need.  The file is
    # mixins/touchscreen's; this line is all that mixin needs from here, and
    # it is also how your own ~/.config/mango/config.conf reaches it -- that
    # `source=`s this file, which `source=`s that one.
    source=/etc/mango/touchscreen.conf
  '');

  # mango's own default config, with the two places that name rofi pointed
  # at the menu we have instead (its `source=` line at the end could only
  # add a second Alt+Space, and mango would then run both), and our line.
  mango-config = p.runCommand "mango-config.conf" { } ''
    sed -e 's|^bind=Alt,space,spawn,rofi -show drun$|bind=Alt,space,spawn,sixos-launcher|' \
        -e 's|layer_name:rofi$|layer_name:instantmenu|' \
        ${pk.mangowc.src}/assets/config.conf > $out
    grep -q 'spawn,sixos-launcher' $out    # upstream renamed the bind
    printf '\n# clipboard, screenshots, media keys, the menu (sixos-config: mixins/desktop)\nsource=/etc/mango/sixos.conf\n' >> $out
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
  ] ++ (with p; [
    foot                    # terminal   (Alt+Return)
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
