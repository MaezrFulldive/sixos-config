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
#   - portals (screen sharing, screenshots, file pickers) and mako
#     (notifications; `notify-send hi`, `makoctl dismiss`) start on demand
#     over D-Bus; the files that say which portal does what are in
#     sw/etc/xdg (XDG_CONFIG_DIRS)
#   - the keyring is KeePassXC, on a host that has it (the `apps` mixin):
#     it owns org.freedesktop.secrets, so a program that stores a password
#     stores it in your database (`secrets` below)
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
, keepassxc          # the host uses the apps mixin (KeePassXC: the keyring then)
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

  # Where the session bus listens.  dbus-run-session used to pick a random
  # name in /tmp, which only a process that inherited
  # DBUS_SESSION_BUS_ADDRESS could find; $XDG_RUNTIME_DIR/bus is the path
  # GLib, sd-bus and `busctl --user` fall back to when that variable is
  # unset, so a program started outside the session -- from tty2, over ssh,
  # or inside a bubblewrap sandbox -- reaches the same bus.  /run/user/<uid>
  # is 0700 and is emptied at boot; /tmp is neither.
  session-bus = "/run/user/${uid}/bus";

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
    DBUS_SESSION_BUS_ADDRESS = "unix:path=${session-bus}";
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

  # Programs that draw a window cannot be started next to mango, only after
  # it: mango-session runs them before it (so that it can stop them again
  # when mango exits, which mango's own `exec-once=` lines are never
  # stopped), and at that point there is no Wayland socket yet and no
  # WAYLAND_DISPLAY -- a toolkit finds no display and the program exits at
  # once.  So each of them is started through this: it waits for the socket
  # mango creates, names it in WAYLAND_DISPLAY, and only then execs the
  # program.  (`wayland-0.lock` matches the same glob and is not a socket.)
  sixos-await-mango = p.writeShellScript "sixos-await-mango" ''
    for _ in $(seq 150); do
      for sock in "$XDG_RUNTIME_DIR"/wayland-[0-9]*; do
        case $sock in *.lock) continue ;; esac
        [ -S "$sock" ] || continue
        export WAYLAND_DISPLAY="''${sock##*/}"
        exec "$@"
      done
      sleep 0.1
    done
    echo "sixos-await-mango: no Wayland socket after 15 s, not starting: $*" >&2
  '';

  ############################################################################
  # The keyring: KeePassXC
  ############################################################################
  #
  # gnome-keyring used to own org.freedesktop.secrets, which is the bus name
  # a program asks for when it wants to store a password (Discord's login
  # token, NetworkManager's Wi-Fi keys, a browser's saved passwords).  On a
  # host with the `apps` mixin KeePassXC owns it instead, so those passwords
  # go into the same database as the ones you type yourself -- and travel
  # with it, through Syncthing, to every machine.
  #
  # Three things are needed, and the first two are here:
  #
  #   1. FdoSecrets/Enabled in keepassxc.ini.  It is off by default; without
  #      it KeePassXC never claims the name (./secrets, below).
  #   2. KeePassXC running.  It registers the name itself rather than being
  #      started on demand, so the session starts it -- and the .service file
  #      below is the fallback for when it isn't running, e.g. the first
  #      login after a `switch` that left it out.
  #   3. A group in the database marked as exposed, in Database Settings ->
  #      Secret Service Integration.  That lives inside the .kdbx, so no
  #      configuration here can do it: it is done once, in the GUI
  #      (docs/configuring.md).
  #
  # Until 3 is done the bus name is there and every request is answered with
  # "no collection", which is what a program with nowhere to store a password
  # sees -- the same as no keyring at all, not an error.

  # The keys this depends on.  KeePassXC writes keepassxc.ini itself, whenever
  # any setting changes, so it cannot be a read-only link from the generation
  # like the dotfiles mixin's files; `sixos-secrets` edits it instead, adding
  # a key to the section it belongs to (or a new section at the end) and
  # copying every other line through unchanged.
  #
  # Set at every login, not just when absent.  KeePassXC turns this one off
  # *itself* and writes that to the file: when registering
  # org.freedesktop.secrets fails -- a second KeePassXC starting while one
  # already holds the name, which a stale single-instance lock in /tmp is
  # enough to cause -- `FdoSecrets::settings()->setEnabled(false)` is what it
  # does about it.  Nothing says so out loud, and from then on programs
  # silently have nowhere to put a password.  Since this is the one setting
  # the whole keyring rests on, the session puts it back rather than leaving
  # the machine quietly without a keyring.  (The GUI toggle still works for
  # as long as the session lasts.)
  keepassxc-enforced = {
    "FdoSecrets/Enabled" = "true";
  };

  # Set once, when absent, and yours to change afterwards: these are
  # preferences, and none of them can break the keyring.
  keepassxc-defaults = {
    # Closing the window would otherwise quit KeePassXC and take the Secret
    # Service with it.  With no tray icon (there is no StatusNotifierWatcher
    # under mango) KeePassXC minimises the window instead of hiding it, so it
    # cannot become unreachable.
    "GUI/MinimizeOnClose" = "true";
    # ... and logging in should not open a password manager in your face.
    "GUI/MinimizeOnStartup" = "true";
    # The SSH agent: an entry that carries a private key is offered to the
    # session's ssh-agent (SSH_AUTH_SOCK, set above) instead of the key
    # sitting unencrypted in ~/.ssh.  Off by default, and harmless on: it
    # does nothing until an entry actually has a key attached.
    "SSHAgent/Enabled" = "true";
    # Browser integration, the keepassxc-proxy end of it.  Also off by
    # default and harmless on: nothing happens until the extension is
    # installed on the other side (docs/configuring.md).
    "Browser/Enabled" = "true";
  };

  # Copies an ini through with `sect`/`key` set to `val`.  A key that isn't
  # there is added after its section's last `key=value` (not after a comment
  # or blank line trailing it), and a section that isn't there is added at the
  # end.  A key that *is* there is rewritten only with `-v force=1`; without
  # it the existing line is kept, whatever its value.  Every other line of the
  # input is printed exactly as it came in, so none of KeePassXC's own
  # settings -- including the KeeShare keys, which are long quoted XML -- can
  # be mangled by this.
  set-setting = p.writeText "sixos-set-setting.awk" ''
    {
      line[NR] = $0
      if ($0 ~ /^[[:space:]]*\[/) {
        s = $0; sub(/^[^[]*\[/, "", s); sub(/\].*/, "", s)
        section = s
        if (section == sect) { at = NR; seen = 1 }
      } else if ($0 ~ /=/ && section == sect) {
        k = $0; sub(/=.*/, "", k); gsub(/[[:space:]]/, "", k)
        at = NR
        if (k == key) { have = 1; atkey = NR }
      }
    }
    END {
      for (i = 1; i <= NR; i++) {
        if (have && force && i == atkey) print key "=" val
        else print line[i]
        if (!have && seen && i == at) print key "=" val
      }
      if (!have && !seen) {
        if (NR > 0) print ""
        print "[" sect "]"
        print key "=" val
      }
    }
  '';

  # One `awk | mv` per setting, for ./sixos-secrets below
  apply-settings = force: settings: lib.concatStrings (lib.mapAttrsToList (name: value: ''
    awk -v sect=${lib.escapeShellArg (builtins.head (lib.splitString "/" name))} \
        -v key=${lib.escapeShellArg (builtins.elemAt (lib.splitString "/" name) 1)} \
        -v val=${lib.escapeShellArg value} ${lib.optionalString force "-v force=1 "}\
        -f ${set-setting} "$ini" > "$ini.sixos-new"
    mv -f "$ini.sixos-new" "$ini"
  '') settings);

  sixos-secrets = p.writeShellApplication {
    name = "sixos-secrets";
    # p.keepassxc, not `with p; [ keepassxc ... ]`: the argument of that name
    # is this mixin's "the host has KeePassXC" and would shadow the package.
    runtimeInputs = [ p.keepassxc ] ++ (with p; [ gawk coreutils ]);
    text = ''
      ini="''${XDG_CONFIG_HOME:-$HOME/.config}/keepassxc/keepassxc.ini"
      mkdir -p "$(dirname "$ini")"
      touch "$ini"
      ${apply-settings true keepassxc-enforced}
      ${apply-settings false keepassxc-defaults}
      exec keepassxc "$@"
    '';
  };

  # What D-Bus starts when something asks for org.freedesktop.secrets and
  # KeePassXC is not running.  It takes the place of gnome-keyring's file of
  # the same name, which is gone with the package.  (Starting a window this
  # way works because mango's `dbus-update-activation-environment` line has
  # given the bus WAYLAND_DISPLAY; a program that asks for a secret before
  # that waits for the unlock instead of failing.)
  secrets-service = p.linkFarm "sixos-secrets-service" {
    "share/dbus-1/services/org.freedesktop.secrets.service" =
      p.writeText "org.freedesktop.secrets.service" ''
        [D-BUS Service]
        Name=org.freedesktop.secrets
        Exec=${p.keepassxc}/bin/keepassxc
      '';
  };

  ############################################################################
  # The portals
  ############################################################################
  #
  # xdg-desktop-portal is the front end; a *backend* implements each
  # interface, and ./portals.conf below says which one does what.  Only two
  # backends are installed:
  #
  #   wlr              Screenshot and ScreenCast (screen sharing)
  #   termfilechooser  FileChooser -- the "open a file" and "save as" dialog
  #                    that a GTK4, Electron or Flatpak program asks the
  #                    portal for, answered here by nnn in a foot window
  #
  # There is no xdg-desktop-portal-gtk, so the interfaces only it provided are
  # gone with it.  The one that is missed outside a sandbox is **Settings**,
  # which is how a program asks for the system's light/dark preference:
  # without it Chromium, Electron and GTK4 programs use their own default
  # instead of following one setting.  AppChooser (the "Open with ..." dialog
  # that appears when no program is registered for a type), Print, Email,
  # Account, Wallpaper, Lockdown and Access only ever mattered to sandboxed
  # programs, and there are none here.  Putting them back is one package and
  # one line: add `xdg-desktop-portal-gtk` below and `default=gtk` in
  # ./portals.conf.
  #
  # Notification needs no backend: a program here is not sandboxed and talks
  # to mako over org.freedesktop.Notifications directly.

  # xdg-desktop-portal-wlr has no output picker of its own.  With
  # `chooser_type=default` it looks for one among slurp, wmenu, wofi, rofi,
  # bemenu, mew and fuzzel on $PATH and, finding none, screencasts an
  # arbitrary output without asking -- which is why screen sharing on a
  # wlroots desktop is so often reported as "picks the wrong screen" or
  # "silently does nothing".  slurp is installed here (the screenshot tools
  # use it), so it is named outright, by path: click a screen to share it.
  #
  # xdpw reads this from /etc/xdg (not XDG_CONFIG_DIRS, so not from sw/etc/xdg
  # like portals.conf); ~/.config/xdg-desktop-portal-wlr/config still wins.
  wlr-config = p.writeText "xdg-desktop-portal-wlr.conf" ''
    [screencast]
    chooser_type=simple
    chooser_cmd=${p.slurp}/bin/slurp -f %o -or
  '';

  # What termfilechooser runs to ask you for a file.  It is upstream's own
  # nnn wrapper -- which knows nnn's `-p` pick mode, and the `cd '...'`
  # that nnn writes when it is asked for a directory -- with the two things
  # it cannot assume on a machine with no /usr: the programs it calls, and a
  # terminal to call them in (it falls back to kitty, which isn't here).
  # bash is in that list for the `sh -c` the wrapper itself runs -- PATH is
  # replaced here, not extended, so a shell has to be named too.
  sixos-filechooser = p.writeShellScript "sixos-filechooser" ''
    export PATH=${lib.makeBinPath (with p; [ nnn foot bash coreutils gnused ])}
    export TERMCMD=${lib.escapeShellArg "${p.foot}/bin/foot --title=termfilechooser"}
    exec ${p.xdg-desktop-portal-termfilechooser}/share/xdg-desktop-portal-termfilechooser/nnn-wrapper.sh "$@"
  '';

  # termfilechooser's own config, read from /etc/xdg like xdpw's above.
  # `cmd` is an absolute path, so none of the /usr/share directories it would
  # otherwise search for a wrapper have to exist.
  filechooser-config = p.writeText "xdg-desktop-portal-termfilechooser.conf" ''
    [filechooser]
    cmd=${sixos-filechooser}
    default_dir=$HOME
    # open where the program suggests, so "save this download" starts in
    # ~/Downloads rather than wherever you were last
    open_mode=suggested
    save_mode=suggested
  '';

  # ly starts the session's `Exec=` command, which is changed from `mango` to
  # `mango-session`.  There is no systemd/logind to provide a session bus or
  # user services, so this does it: everything started here runs as you and
  # is stopped when mango exits.
  mango-session = p.writeShellScript "mango-session" ''
    ${lib.concatStrings (lib.mapAttrsToList (k: v: "export ${k}=${lib.escapeShellArg v}\n") session-env)}

    # The session bus, on the socket DBUS_SESSION_BUS_ADDRESS names above.
    # A session that was killed rather than logged out leaves the socket
    # behind, and dbus-daemon will not listen on a path that already exists,
    # so a socket nothing answers on is removed first.  (Nothing else uses
    # this path: the Ping is what tells a live bus from a leftover one.)
    if ! ${dbus}/bin/dbus-send --session --print-reply --dest=org.freedesktop.DBus \
         / org.freedesktop.DBus.Peer.Ping >/dev/null 2>&1; then
      rm -f ${session-bus}
      ${dbus}/bin/dbus-daemon --nofork --nopidfile \
        --config-file=${dbus}/share/dbus-1/session.conf \
        --address=unix:path=${session-bus} &
      for _ in $(seq 50); do
        [ -S ${session-bus} ] && break
        sleep 0.1
      done
    fi

    ${sixos-audio} &
    ${sixos-ssh-agent} &
    ${lib.concatMapStrings (cmd: "${sixos-await-mango} ${cmd} &\n")
      (lib.optional keepassxc "${sixos-secrets}/bin/sixos-secrets" ++ session-commands)}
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
    # Which backend implements what (`portals` above).  `default=none` rather
    # than a catch-all backend: every interface either has a backend named
    # here or has none, so nothing is answered by a backend that happens to
    # claim this desktop in its .portal file's `UseIn=`.
    #
    # There is no line for org.freedesktop.impl.portal.Secret either: that
    # backend was gnome-keyring's, and only a sandboxed program asks for it --
    # a program outside a sandbox talks to org.freedesktop.secrets directly,
    # which is KeePassXC (`secrets` above).
    "etc/xdg/xdg-desktop-portal/mango-portals.conf" = p.writeText "mango-portals.conf" ''
      [preferred]
      default=none
      org.freedesktop.impl.portal.ScreenCast=wlr
      org.freedesktop.impl.portal.Screenshot=wlr
      org.freedesktop.impl.portal.FileChooser=termfilechooser
      org.freedesktop.impl.portal.Inhibit=none
    '';

    # nnn as the file manager, for everything that opens a folder.  nnn's own
    # nnn.desktop says `Terminal=true`, which the menu honours (it puts
    # $TERMINAL in front) but `xdg-open` does not -- it has no Terminal
    # handling at all and would run nnn with no terminal, which just fails.
    # So the entry that `inode/directory` points at names foot itself.
    "share/applications/sixos-files.desktop" = p.writeText "sixos-files.desktop" ''
      [Desktop Entry]
      Type=Application
      Name=Files
      GenericName=File Manager
      Comment=Browse files with nnn
      Exec=${p.foot}/bin/foot --title=files ${p.nnn}/bin/nnn %f
      Icon=nnn
      Terminal=false
      MimeType=inode/directory;
      Categories=System;FileTools;FileManager;
      Keywords=file;manager;browser;nnn;folder;directory;
      StartupWMClass=files
    '';
  } // {
    # There can only be one mimeapps.list -- that is the only name the spec
    # reads, so every default lives in this one file.  Folders open in nnn
    # whoever asks: `xdg-open .`, a browser's "show in folder", the menu's
    # `sixos-open`.  A machine with no browser mixin still gets this much.
    "etc/xdg/mimeapps.list" = p.writeText "mimeapps.list" (''
      [Default Applications]
      inode/directory=sixos-files.desktop
    '' + lib.optionalString (browser != null) ''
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
  # linked into /etc/xdg by ./default.nix: neither backend reads
  # XDG_CONFIG_DIRS, so sw/etc/xdg (where portals.conf goes) is no use to them
  inherit wlr-config filechooser-config;

  packages = [
    xdg-config      # first: its mango-portals.conf wins over mango's own
    mango
    sixos-screenshot
  ] ++ lib.optionals keepassxc [
    sixos-secrets       # KeePassXC, with the settings the Secret Service needs
    secrets-service     # ... and what starts it when something asks for a secret
  ] ++ (with p; [
    foot                    # terminal   (Alt+Return)
    mesa                    # GPU drivers
    xdg-desktop-portal xdg-desktop-portal-wlr
    xdg-desktop-portal-termfilechooser   # the FileChooser portal, answered by nnn
    nnn                     # the file manager, and the file picker (`sixos-filechooser`)
    pipewire wireplumber    # sound; `wpctl status` shows the devices
    wl-clipboard            # wl-copy, wl-paste
    mako libnotify          # notifications (started by the first one), notify-send
    cliphist wl-clip-persist
    libsecret               # `secret-tool`, and the library programs store passwords through
    grim slurp wayfreeze satty      # screenshots
    wev                     # shows key and mouse events (for writing bindings)
    dbus                    # dbus-update-activation-environment
    xdg-utils               # xdg-open
    brightnessctl
    adwaita-icon-theme hicolor-icon-theme
  ]);
}
