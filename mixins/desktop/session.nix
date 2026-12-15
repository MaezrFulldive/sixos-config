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
, locale-env         # LANG and the locale data, TZ (../base/locale.nix, timezone.nix)
, keyboard           # { layout, variant } (../base/keyboard.nix)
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

    # Every toolkit's "open a file" dialog goes through the portal, which is
    # to say through nnn (`portals` below).  Without these each toolkit draws
    # its own: GTK its file chooser, Qt its own, and the portal would only
    # ever be used by sandboxed programs.
    #
    # GTK_USE_PORTAL also covers Chromium and Electron -- Discord, Helium --
    # because they ask GTK for the dialog rather than talking to the portal
    # themselves, so telling GTK to use the portal is what moves them too.
    GTK_USE_PORTAL = "1";
    # Qt's portal platform theme (qtbase ships libqxdgdesktopportal.so): the
    # file dialog, and the light/dark preference from the Settings portal.
    QT_QPA_PLATFORMTHEME = "xdgdesktopportal";
    # There is no at-spi accessibility bus here, and every GTK program says so
    # on startup ("Unable to acquire the address of the accessibility bus ...
    # GTK_A11Y should be set to 'none'"), which is GTK telling us to set this.
    # Take it out again if you ever add at-spi2-core and want a screen reader.
    GTK_A11Y = "none";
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
  # It also tells the session bus what WAYLAND_DISPLAY is, which matters more
  # than it looks: a program D-Bus *activates* inherits the bus's activation
  # environment, not the session's, and mango's own
  # `dbus-update-activation-environment` line cannot run before mango is up.
  # A portal backend activated in that window -- and at login something always
  # is -- gets no WAYLAND_DISPLAY, so every terminal or menu it goes on to
  # start has no display to open and dies, which is what the file dialog and
  # the screen-share chooser silently failing looked like.  Only
  # WAYLAND_DISPLAY is pushed, the one value just worked out here: anything
  # else risks overwriting a good value with an empty one from whatever
  # environment this happens to be running in.
  sixos-await-mango = p.writeShellScript "sixos-await-mango" ''
    for _ in $(seq 150); do
      for sock in "$XDG_RUNTIME_DIR"/wayland-[0-9]*; do
        case $sock in *.lock) continue ;; esac
        [ -S "$sock" ] || continue
        export WAYLAND_DISPLAY="''${sock##*/}"
        ${dbus}/bin/dbus-update-activation-environment WAYLAND_DISPLAY \
          >/dev/null 2>&1 || true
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

    # Don't ask again for every program, every time it starts.  KeePassXC's
    # default is to put up an "allow this program to read these entries?"
    # dialog per request, and its Remember button remembers only for the
    # lifetime of that D-Bus connection -- so a program that is restarted
    # asks again, for ever.  Discord asking on every single launch is that
    # dialog.  With this off, a program that can reach the Secret Service may
    # read the entries in the exposed group, which is what putting them in a
    # group marked "exposed" said in the first place.
    #
    # FdoSecrets/ShowNotification stays on (its default), deliberately: with
    # no dialog, mako saying "Discord read <entry>" is what is left to notice
    # by.  FdoSecrets/ConfirmDeleteItem stays on too -- deleting is not
    # reading.
    "FdoSecrets/ConfirmAccessItem" = "false";

    # ... and don't re-lock the database out from under it.  KeePassXC locks
    # after 15 minutes idle by default, and every lock means the next program
    # that wants a password puts a master-password prompt on the screen.
    # What replaces it is the screen lock: `sixos-lock` runs `keepassxc
    # --lock` (mixins/desktop/menu), so the database is unlocked exactly
    # while the session is, and locked by the same key -- and by the same
    # `menu-idle` timeout -- that locks everything else.
    #
    # Security/LockDatabaseScreenLock, KeePassXC's own version of that, is no
    # use here: it listens for org.freedesktop.ScreenSaver on the session bus
    # and swaylock sends no such signal (there is no screensaver service and
    # no logind), so it would never once fire.
    "Security/LockDatabaseIdle" = "false";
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

  # The GTK settings both GTK3 and GTK4 read, from sw/etc/xdg through
  # XDG_CONFIG_DIRS and from /etc/xdg (the `xdg-etc` target in ./default.nix)
  # for a program the session did not start.  ~/.config/gtk-3.0/settings.ini
  # wins over both, which is where a change of your own belongs.
  # GTK3 and GTK4 do not take the same keys, and GTK warns on stderr about
  # every key it does not know ("Unknown key gtk-... in .../settings.ini"), so
  # they get a file each rather than one shared file with the union in it.
  # What they have in common is here.
  gtk-settings-common = ''
    gtk-theme-name=Adwaita
    gtk-icon-theme-name=Adwaita
    gtk-cursor-theme-name=Adwaita
    gtk-cursor-theme-size=24
    gtk-font-name=Noto Sans 11
    # The titlebar is mango's business, not GTK's.
    gtk-decoration-layout=:
  '';

  gtk3-settings = p.writeText "gtk3-settings.ini" (''
    [Settings]
  '' + gtk-settings-common + ''
    # Adwaita's dark variant, built into GTK -- no theme package to install.
    # GTK3 from 3.24.39 also reads the Settings portal's colour scheme
    # (luminous), and this is what an older one reads instead.
    gtk-application-prefer-dark-theme=true
    # No button or menu icons: GTK's own default for over a decade, and the
    # icon themes no longer carry half of them.  (GTK4 dropped both keys.)
    gtk-button-images=0
    gtk-menu-images=0
  '');

  # GTK4 has libadwaita rather than a theme, and takes light/dark from the
  # Settings portal, so neither gtk-theme-name nor prefer-dark-theme does
  # anything here -- the font, the icons and the cursor still do.
  gtk4-settings = p.writeText "gtk4-settings.ini" (''
    [Settings]
  '' + gtk-settings-common);

  # xdg-desktop-portal-wlr, able to share a window with a browser; see the
  # patch.
  xdpw = p.xdg-desktop-portal-wlr.overrideAttrs (o: {
    patches = (o.patches or [ ]) ++ [
      ../../patches/xdg-desktop-portal-wlr/0001-restore-a-shared-window.patch
    ];
  });

  # Both of these backends find their config by searching, in order,
  # $XDG_CONFIG_HOME/<name>/{$XDG_CURRENT_DESKTOP,config} and then
  # SYSCONFDIR/xdg/<name>/{...}.  Their man pages call that second one
  # /etc/xdg, which is true of a /usr install and **not** of this one: meson
  # compiles `-DSYSCONFDIR="<prefix>/etc"` in, so each one only ever looks
  # inside its own store path -- where nothing but its shipped default can
  # be.  Left alone, termfilechooser therefore runs its built-in default of
  # `yazi-wrapper.sh` under `kitty`, neither of which is installed, and the
  # file dialog dies with "could not execute ... exit code -127", which a
  # program sees as AccessDenied and shows as nothing happening at all.
  #
  # So the config is named on the command line instead -- both accept
  # `--config=<file>` -- in our own copy of each backend's D-Bus service
  # file, which outranks the one each backend ships the same way
  # xdg-config's mango-portals.conf outranks mango's own.
  #
  # (`SystemdService=` is left out of them: there is no systemd here, and
  # `Exec=` is what D-Bus falls back to.)
  #
  # hiPrio rather than leaning on the order of `packages`: sw resolves a
  # same-path collision in favour of the earlier package *and warns about it*
  # on every build; it only goes quiet when one side outranks the other.
  # `p.lib.hiPrio`, not `p.hiPrio`: nixpkgs took it off pkgs itself and the
  # alias warns on every evaluation, which is the thing being avoided here.
  #
  # XDPW_PERSIST_MODE=transient: a program may reopen what you have just
  # shared with it without asking again, until it exits -- without it xdpw
  # refuses, and every browser asks twice (the patch on `xdpw` says why).
  portal-services = p.lib.hiPrio (p.linkFarm "sixos-portal-services" {
    "share/dbus-1/services/org.freedesktop.impl.portal.desktop.termfilechooser.service" =
      p.writeText "termfilechooser.service" ''
        [D-BUS Service]
        Name=org.freedesktop.impl.portal.desktop.termfilechooser
        Exec=${p.xdg-desktop-portal-termfilechooser}/libexec/xdg-desktop-portal-termfilechooser --config=${filechooser-config}
      '';
    "share/dbus-1/services/org.freedesktop.impl.portal.desktop.wlr.service" =
      p.writeText "wlr.service" ''
        [D-BUS Service]
        Name=org.freedesktop.impl.portal.desktop.wlr
        Exec=${p.coreutils}/bin/env XDPW_PERSIST_MODE=transient ${xdpw}/libexec/xdg-desktop-portal-wlr --config=${wlr-config}
      '';
    # Only to set RUST_LOG: luminous looks for systemd's bus name every few
    # seconds and warns that there is none, into ~/ly-session.log, for as
    # long as you are logged in.
    "share/dbus-1/services/org.freedesktop.impl.portal.desktop.luminous.service" =
      p.writeText "luminous.service" ''
        [D-BUS Service]
        Name=org.freedesktop.impl.portal.desktop.luminous
        Exec=${p.coreutils}/bin/env RUST_LOG=error ${p.xdg-desktop-portal-luminous}/libexec/xdg-desktop-portal-luminous
      '';
  });

  # luminous answers the Settings portal, which is how a program asks whether
  # to be light or dark.  It reads one file and only one -- a hardcoded
  # $HOME/.config/xdg-desktop-portal-luminous/config.toml, not XDG_CONFIG_HOME
  # and not /etc -- and reloads it as it changes, so the session writes it
  # once, if it isn't there, and leaves it yours to edit afterwards.
  #
  # `color_scheme` must be exactly "dark", "light" or "default": luminous
  # matches it with an `unreachable!()` arm and anything else panics the
  # portal, taking the light/dark answer down with it.  (`contrast` and
  # `reduced_motion` fall back safely, so those are only worth setting if you
  # want them.)
  luminous-config = p.writeText "luminous-config.toml" ''
    # xdg-desktop-portal-luminous: what programs are told to look like.
    # Edit and save -- it is re-read at once, no rebuild and no restart.
    # color_scheme: "dark", "light" or "default" (no preference).  Nothing else.
    color_scheme = "dark"
  '';

  # What xdg-desktop-portal-wlr asks when a program wants to share a screen.
  #
  # It is a `dmenu` chooser: xdpw writes one line per shareable source on
  # stdin -- `Monitor: <name> <description>` for each screen, `Window:
  # <title> (<identifier>)` for each open window -- and reads back the one
  # line that was chosen.  Anything that is not one of those lines counts as
  # "the user said no", so this prints a line through untouched or nothing
  # at all.
  #
  # A window cannot be picked by clicking it: there is no protocol for
  # "which toplevel is under the pointer", only the list of them
  # (ext-foreign-toplevel-list-v1).  So the list goes through instantmenu,
  # like every other list on this machine -- and a *screen*, which can be
  # clicked, is the first entry: slurp names the output under the click, and
  # that name is matched back to the line xdpw gave us.
  sixos-portal-choose = p.writeShellApplication {
    name = "sixos-portal-choose";
    runtimeInputs = [ pk.instantmenu pk.mangowc ] ++ (with p; [ slurp jq gnugrep coreutils ]);
    text = ''
      sources=$(cat)
      [ -n "$sources" ] || exit 0

      click_window="Click a window ..."
      click_screen="Click a screen ..."

      # mango's IPC socket, for the window geometry below.  The compositor
      # puts its path in MANGO_INSTANCE_SIGNATURE for the programs it starts,
      # and this is not one of those -- xdpw started it, and xdpw was started
      # by D-Bus -- so it is found the same way the Wayland socket is.
      if [ -z "''${MANGO_INSTANCE_SIGNATURE:-}" ]; then
        for sock in "$XDG_RUNTIME_DIR"/mango-*.sock; do
          [ -S "$sock" ] || continue
          MANGO_INSTANCE_SIGNATURE=$sock
          export MANGO_INSTANCE_SIGNATURE
          break
        done
      fi

      # What xdpw offered.  A program says whether it wants screens, windows
      # or both, and xdpw lists only what was asked for -- so a program that
      # asks for "a screen" gets no window in the list however many are open.
      # Electron does exactly that: with PipeWire it cannot enumerate sources
      # itself, so Discord's own picker shows a single "Entire Screen" entry
      # and the request that follows asks for a monitor alone.
      #
      # xdpw is stricter about what it *lists* than about what it accepts: the
      # label that comes back is matched against every output and every
      # toplevel it knows of, `type_mask` having already done its work.  So
      # when no window was offered, the open windows are added here, labelled
      # exactly as xdpw labels them, and picking one works anyway.  (Should a
      # title change between this and the match, the label stops matching and
      # nothing is shared -- no worse than having cancelled.)
      # One query, read twice: the list below and the boxes further down
      # describe the same windows, and asking mango twice would let one
      # appear in the menu without a box to click (or the other way about).
      clients=$(mmsg get all-clients 2>/dev/null || true)

      # (a title is one line of the menu, and one line of xdpw's stdin, so a
      # stray newline or tab in one becomes a space -- the same gsub the
      # window switcher does in ./menu, for the same reason.)
      if ! printf '%s\n' "$sources" | grep -q '^Window: '; then
        windows=$(printf '%s' "$clients" \
          | jq -r '.clients[]? | select(.is_visible) |
                   "Window: \(.title // "" | gsub("[\\n\\t]"; " ")) (\(.foreign_toplevel_id))"' \
              2>/dev/null || true)
        [ -z "$windows" ] || sources="$sources"$'\n'"$windows"
      fi

      # One slurp box per window that is both on screen and in the list,
      # labelled with its identifier.  `foreign_toplevel_id` is mango's name
      # for the very identifier xdpw puts in its label, so the two join
      # exactly -- the identifier, never the title, is what is matched on.
      #
      # A window on another tag has no box: `is_visible` is false and there is
      # nothing on screen to click.  It stays in the menu below.
      boxes=""
      while read -r geom size id; do
        [ -n "''${id:-}" ] || continue
        case $sources in
          *"($id)"*) boxes="''${boxes}$geom $size $id"$'\n' ;;
        esac
      done <<EOF
      $(printf '%s' "$clients" \
        | jq -r '.clients[]? | select(.is_visible) |
                 "\(.x),\(.y) \(.width)x\(.height) \(.foreign_toplevel_id)"' 2>/dev/null || true)
      EOF

      menu=""
      [ -n "$boxes" ] && menu="$click_window"$'\n'
      menu="''${menu}$click_screen"$'\n'"$sources"

      choice=$(printf '%s\n' "$menu" | instantmenu -l 12 -r -p 'share') || exit 0
      [ -n "$choice" ] || exit 0              # Escape: nothing is shared

      case $choice in
        "$click_window")
          # -r restricts the selection to the boxes on stdin; %l prints the
          # label of the one clicked, which is the window's identifier.
          id=$(printf '%s' "$boxes" | slurp -r -f '%l') || exit 0
          [ -n "$id" ] || exit 0
          printf '%s\n' "$sources" | grep -m1 -F "($id)" || exit 0
          ;;
        "$click_screen")
          # -o selects a whole output, -r keeps the selection to one of them
          name=$(slurp -f '%o' -or) || exit 0
          [ -n "$name" ] || exit 0
          # xdpw labels a screen "Monitor: <name> <description>", so match the
          # name exactly -- up to the space before the description, or the end
          # of the line when there is no description.
          printf '%s\n' "$sources" | grep -m1 -E "^Monitor: $name( |$)" || exit 0
          ;;
        *)
          printf '%s\n' "$choice"
          ;;
      esac
    '';
  };

  # Left at `chooser_type=default` xdpw looks for a picker among slurp,
  # wmenu, wofi, rofi, bemenu, mew and fuzzel on $PATH and, finding none,
  # screencasts an arbitrary output without asking -- which is why screen
  # sharing on a wlroots desktop is so often reported as "picks the wrong
  # screen" or "silently does nothing".  Ours is named outright, by path.
  #
  # ~/.config/xdg-desktop-portal-wlr/config still wins over this.
  wlr-config = p.writeText "xdg-desktop-portal-wlr.conf" ''
    [screencast]
    chooser_type=dmenu
    chooser_cmd=${sixos-await-mango} ${sixos-portal-choose}/bin/sixos-portal-choose
  '';

  # What termfilechooser runs to ask you for a file, as
  #
  #   sixos-filechooser multiple directory save path out debug terminal...
  #
  # and what it picks goes into the file `out`, one path per line.  This
  # replaces upstream's nnn-wrapper.sh, which can't be used here:
  #
  #  - the terminal to use comes from the *backend's* TERMCMD, as the last
  #    arguments, and is kitty by default; setting TERMCMD in a wrapper, as
  #    this once did, changes nothing;
  #  - it "saves" by having you open a placeholder file in nnn, so a new name
  #    can only be given by renaming that, and an existing file can't be
  #    overwritten at all (the suggestion becomes old_1.txt);
  #  - `path` arrives with every ' written as '\''', as if for a shell that
  #    no longer runs it.
  #
  # And picking nothing has to be an error here: when the wrapper succeeds
  # with an empty `out` the backend never answers, and the program waits
  # for its dialog forever.
  #
  # through sixos-await-mango: this runs inside a portal backend, which may
  # have been activated before the bus knew WAYLAND_DISPLAY, and foot needs
  # it.  With the socket already there it costs one glob.
  sixos-filechooser = p.writeShellScript "sixos-filechooser" ''
    q="'\\'''"
    path=''${4//"$q"/"'"}
    rm -f -- "$5"
    ${sixos-await-mango} ${p.foot}/bin/foot --title=termfilechooser \
      ${sixos-filechooser-tui}/bin/sixos-filechooser-tui "$1" "$2" "$3" "$path" "$5"
    [ -s "$5" ]
  '';

  # The dialog itself, inside that terminal.  Opening is nnn's pick mode:
  # Enter takes a file, or Space marks several; for a folder, go into it and
  # quit.  Saving is a line to edit, already holding the suggested name.
  #
  # (Not writeShellApplication: its bash is built without readline, and the
  # line to edit is readline's.  The check is the same one.)
  sixos-filechooser-tui = p.writeTextFile {
    name = "sixos-filechooser-tui";
    executable = true;
    destination = "/bin/sixos-filechooser-tui";
    checkPhase = ''
      ${p.shellcheck-minimal}/bin/shellcheck "$target"
    '';
    text = ''
      #!${p.bashInteractive}/bin/bash
      set -euo pipefail
      export PATH=${lib.makeBinPath (with p; [ nnn bashInteractive coreutils ])}
      directory=$2 save=$3 path=$4 out=$5

      # Where nnn was when it quit: it writes  cd '/the/folder'  to
      # $NNN_TMPFILE, with a ' in the name as '\'''.
      folder_of() {
        local s
        s=$(cat "$1"; printf x); s=''${s%x}
        case $s in
          "cd '"*) s=''${s#"cd '"}; s=''${s%$'\n'}; s=''${s%"'"}
                   printf '%s' "''${s//"'\\'''"/"'"}" ;;
          *) printf '%s' "''${s%$'\n'}" ;;
        esac
      }

      if [ "$save" != 1 ]; then
        if [ "$directory" = 1 ]; then
          NNN_TMPFILE=$out nnn -p "$out" "$path"
          [ -s "$out" ] || exit 1
          picked=$(folder_of "$out")
          printf '%s\n' "$picked" > "$out"
        else
          nnn -p "$out" "$path"
        fi
        exit 0
      fi

      tmp=$(mktemp)
      trap 'rm -f "$tmp"' EXIT
      name=''${path##*/}
      line=$path

      # Tab completes the whole line as one path, spaces and all (readline's
      # own completion would break it at the first space).
      complete_path() {
        local typed=$READLINE_LINE m common
        # shellcheck disable=SC2088   # a typed ~, not one to expand
        case $typed in "~/"*) typed=$HOME/''${typed#"~/"} ;; esac
        local found=("$typed"*)
        [ -e "''${found[0]}" ] || return 0
        common=''${found[0]}
        for m in "''${found[@]}"; do
          while [ "''${m#"$common"}" = "$m" ]; do common=''${common%?}; done
        done
        if [ "''${#found[@]}" = 1 ] && [ -d "$common" ]; then common=$common/; fi
        READLINE_LINE=$common READLINE_POINT=''${#common}
      }
      set -o emacs
      bind -x '"\t": complete_path' 2>/dev/null
      # Ctrl+O ends the line with a ^A, which no one types, to say "browse"
      bind '"\C-o": "\C-e\C-v\C-a\C-m"' 2>/dev/null

      browse() {    # a folder to start in; sets $line
        : > "$tmp"
        NNN_TMPFILE=$tmp nnn -p "$tmp" "$1" || true
        [ -s "$tmp" ] || return 0
        local picked
        picked=$(folder_of "$tmp")
        if [ -d "$picked" ]; then line=''${picked%/}/$name; else line=$picked; fi
      }

      while :; do
        printf '\n  Enter: save    Tab: complete    Ctrl+O: browse    Ctrl+C: cancel\n\n'
        IFS= read -e -r -p "Save as: " -i "$line" line || exit 1
        ask_browse=
        case $line in *$'\001') line=''${line%$'\001'}; ask_browse=1 ;; esac
        # shellcheck disable=SC2088
        case $line in
          "") line=$path; continue ;;
          "~/"*) line=$HOME/''${line#"~/"} ;;
          /*) ;;
          *) line=''${path%/*}/$line ;;
        esac
        folder=''${line%/*}/

        if [ -n "$ask_browse" ] || [ -d "$line" ]; then
          if [ -d "$line" ]; then folder=$line; else name=''${line##*/}; fi
          while [ ! -d "$folder" ]; do folder=''${folder%/}; folder=''${folder%/*}/; done
          browse "$folder"
          continue
        fi
        name=''${line##*/}
        if [ -z "$name" ] || [ ! -d "$folder" ]; then
          read -r -n 1 -p "There is no folder $folder -- make it? [y/N] " yes; echo
          if [ "$yes" = y ]; then mkdir -p -- "$folder" || true; fi
          [ -n "$name" ] && [ -d "$folder" ] || continue
        fi
        if [ -e "$line" ]; then
          read -r -n 1 -p "$name is already there -- replace it? [y/N] " yes; echo
          [ "$yes" = y ] || continue
        fi
        if [ ! -w "$folder" ] && [ ! -w "$line" ]; then
          echo "You can't write to $folder"
          continue
        fi
        printf '%s\n' "$line" > "$out"
        exit 0
      done
    '';
  };

  # termfilechooser's own config.  `cmd` is an absolute path, so none of the
  # /usr/share directories it would otherwise search for a wrapper have to
  # exist.  Which file this is comes from `portal-services` below, not from
  # any directory the backend searches.
  filechooser-config = p.writeText "xdg-desktop-portal-termfilechooser.conf" ''
    [filechooser]
    cmd=${sixos-filechooser}
    default_dir=$HOME
    # open where the program suggests, so "save this download" starts in
    # ~/Downloads rather than wherever you were last
    open_mode=suggested
    save_mode=suggested
    # no placeholder file with instructions in it at the suggested path:
    # sixos-filechooser asks for the name itself
    create_help_file=0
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

    # ~/Documents, ~/Downloads, ~/Pictures, ~/Projects ... made if they are
    # missing, and written to ~/.config/user-dirs.dirs where a file dialog or
    # `xdg-user-dir PROJECTS` reads them.  nixpkgs' xdg-user-dirs carries
    # PROJECTS in its defaults on top of the standard set, and the wrapper
    # puts its own etc/xdg on XDG_CONFIG_DIRS, so it finds them whatever the
    # session set.  It only ever adds, so a directory you moved or deleted
    # stays as you left it.
    ${p.xdg-user-dirs}/bin/xdg-user-dirs-update || true

    # luminous's one file (see above), written once and then left alone
    # $HOME/.config, not $XDG_CONFIG_HOME: luminous hardcodes it
    luminous_config="$HOME/.config/xdg-desktop-portal-luminous/config.toml"
    if [ ! -e "$luminous_config" ]; then
      ${p.busybox}/bin/mkdir -p "''${luminous_config%/*}" &&
        ${p.busybox}/bin/cp ${luminous-config} "$luminous_config" &&
        ${p.busybox}/bin/chmod u+w "$luminous_config" || true
    fi

    # The login screen doesn't wait for the GPU, the seat, the sound cards or
    # the touchpad, so wait here (targets.session-ready in ./default.nix).
    # Normally it is long since done.  Twenty seconds at most: a session with
    # a device missing is better than none.
    for _ in $(${p.busybox}/bin/seq 200); do
      [ -e /run/session-ready ] && break
      ${p.busybox}/bin/sleep 0.1
    done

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

    # the keyboard (settings.keyboard-layout, keyboard-variant)
    xkb_rules_layout=${keyboard.layout}
    xkb_rules_variant=${keyboard.variant}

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
    # These two are here to be read and edited, not to be found: neither
    # backend would ever look in this directory (see `portal-services`
    # above -- each is told its config file on the command line instead).
    # Copy one to ~/.config/<name>/config and that copy wins, since that
    # *is* a directory they search.
    "etc/xdg/xdg-desktop-portal-wlr/config" = wlr-config;
    "etc/xdg/xdg-desktop-portal-termfilechooser/config" = filechooser-config;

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
      org.freedesktop.impl.portal.Settings=luminous
      org.freedesktop.impl.portal.Access=luminous
      org.freedesktop.impl.portal.RemoteDesktop=luminous
      org.freedesktop.impl.portal.Inhibit=none
    '';

    # GTK does not ask the portal what a theme *is*, only (since 3.24.39)
    # whether to be dark -- so the theme, the icons, the cursor and the UI
    # font are set here, and the light/dark preference comes from the
    # Settings portal (luminous) on top.  Both halves are needed: without
    # this file a GTK program falls back to Adwaita at its default size with
    # whatever icon theme it finds first, which is what "the GTK theme is
    # broken" looks like.
    #
    # gtk-application-prefer-dark-theme is Adwaita's own dark variant, built
    # into GTK -- no theme package to install - and it is what an older GTK3
    # program that ignores the portal reads instead.
    "etc/xdg/gtk-3.0/settings.ini" = gtk3-settings;
    # GTK4 reads the same keys from its own directory (and takes the colour
    # scheme from the portal; gtk-theme-name it ignores, it has libadwaita).
    "etc/xdg/gtk-4.0/settings.ini" = gtk4-settings;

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

  packages = [
    portal-services # each backend started with --config=<ours> (see above)
    xdg-config      # its mango-portals.conf wins over mango's own
    mango
    sixos-screenshot
    sixos-portal-choose   # which screen or window to share (instantmenu + slurp)
  ] ++ lib.optionals keepassxc [
    sixos-secrets       # KeePassXC, with the settings the Secret Service needs
    secrets-service     # ... and what starts it when something asks for a secret
  ] ++ (with p; [
    foot                    # terminal   (Alt+Return)
    mesa                    # GPU drivers
    xdg-desktop-portal xdpw
    xdg-desktop-portal-termfilechooser   # the FileChooser portal, answered by nnn
    xdg-desktop-portal-luminous          # Settings (light/dark), Access, RemoteDesktop
    nnn                     # the file manager, and the file picker (`sixos-filechooser`)
    xdg-user-dirs           # ~/Documents, ~/Downloads, ~/Projects ... (`mango-session` below)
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
