# What happens between logging in and using the desktop. ly runs
# `mango-session` (near the end of this file), which starts a session bus,
# sound, an ssh-agent and the keyring, and then mango.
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
, fingerprint        # the host uses the fingerprint mixin (KeePassXC takes a finger then)
}:

let
  p = desktop-pkgs;
  pk = import ./packages.nix { inherit lib p; };   # mango 0.16.1
  dbus = p.dbus;
  sw = "/run/current-system/sw";

  # the default browser: Helium, else Firefox, else qutebrowser
  browser =
    if helium then { command = "helium"; desktop-file = "helium.desktop"; }
    else if firefox then { command = "firefox"; desktop-file = "firefox.desktop"; }
    else if qutebrowser then { command = "qutebrowser"; desktop-file = "org.qutebrowser.qutebrowser.desktop"; }
    else null;

  nnn = import ./nnn.nix { inherit lib p; };

  # A fixed path, the one programs try when DBUS_SESSION_BUS_ADDRESS isn't
  # set. So a program started from tty2 or inside a sandbox finds the same
  # bus.
  session-bus = "/run/user/${uid}/bus";

  # Set before the session bus starts, so what the bus starts gets it too.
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

    # Send every "open a file" dialog through the portal, and so to nnn.
    # Chromium and Electron follow the GTK one.
    GTK_USE_PORTAL = "1";
    # the same, for Qt
    QT_QPA_PLATFORMTHEME = "xdgdesktopportal";
    # There is no accessibility bus, and GTK complains unless told so. Remove
    # this if you add at-spi2-core for a screen reader.
    GTK_A11Y = "none";
  } // locale-env // lib.optionalAttrs (browser != null) {
    BROWSER = browser.command;
  };

  # Sound. PipeWire needs the real libudev to see the cards
  # (mixins/sound.nix), so this must not inherit the libudev-zero that mango's
  # wrapper sets.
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

  # One ssh-agent for the whole session, always on the same socket.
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

  # Starts a program that needs a window. The session starts these before
  # mango, so this waits for mango's Wayland socket first. It also tells the
  # session bus about WAYLAND_DISPLAY: portals are started by the bus, and
  # without it their dialogs silently fail to open.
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

  # KeePassXC is the keyring: programs that store a password (Discord,
  # browsers) store it in your own database. One step can't be done from here.
  # You have to expose a group in the database, once, in KeePassXC
  # (docs/configuring.md). Until then, programs act as if there were no
  # keyring.

  # Set at every login. KeePassXC rewrites its own config, so it can't be a
  # read-only link. And it turns this key off by itself when it fails to claim
  # the bus name, without saying so.
  keepassxc-enforced = {
    "FdoSecrets/Enabled" = "true";
  };

  # Set once, if missing. Yours to change after that.
  keepassxc-defaults = {
    # closing the window would quit KeePassXC, and the keyring with it
    "GUI/MinimizeOnClose" = "true";
    "GUI/MinimizeOnStartup" = "true";
    # offer keys stored in the database to the ssh-agent
    "SSHAgent/Enabled" = "true";
    # does nothing until you install the browser extension
    "Browser/Enabled" = "true";

    # Don't ask at every start of every program. You get a notification when
    # one reads an entry instead.
    "FdoSecrets/ConfirmAccessItem" = "false";

    # The screen lock locks the database (sixos-lock), so it doesn't also need
    # a timer of its own. KeePassXC's "lock with the screen" option doesn't
    # work here: it waits for a signal that swaylock never sends.
    "Security/LockDatabaseIdle" = "false";
  };

  # Sets `key` in section `sect` of an ini file and leaves every other line
  # alone. An existing key is only replaced with `-v force=1`.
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

  apply-settings = force: settings: lib.concatStrings (lib.mapAttrsToList (name: value: ''
    awk -v sect=${lib.escapeShellArg (builtins.head (lib.splitString "/" name))} \
        -v key=${lib.escapeShellArg (builtins.elemAt (lib.splitString "/" name) 1)} \
        -v val=${lib.escapeShellArg value} ${lib.optionalString force "-v force=1 "}\
        -f ${set-setting} "$ini" > "$ini.sixos-new"
    mv -f "$ini.sixos-new" "$ini"
  '') settings);

  # asks for your finger when KeePassXC wants it
  sixos-finger-agent = p.stdenv.mkDerivation {
    name = "sixos-finger-agent";
    src = ./sixos-finger-agent.c;
    dontUnpack = true;
    nativeBuildInputs = [ p.pkg-config ];
    buildInputs = with p; [ polkit libnotify ];
    buildPhase = ''
      $CC -O2 -Wall -o sixos-finger-agent $src \
        $(pkg-config --cflags --libs polkit-agent-1 libnotify)
    '';
    installPhase = "install -Dm755 sixos-finger-agent $out/bin/sixos-finger-agent";
  };

  # Always start KeePassXC with this, or it can't ask for your finger. If it
  # already runs, this only shows its window.
  sixos-secrets = p.writeShellApplication {
    name = "sixos-secrets";
    # p.keepassxc, because plain `keepassxc` is this file's true/false
    # argument
    runtimeInputs = [ p.keepassxc ] ++ (with p; [ gawk coreutils ]);
    text = ''
      ini="''${XDG_CONFIG_HOME:-$HOME/.config}/keepassxc/keepassxc.ini"
      mkdir -p "$(dirname "$ini")"
      touch "$ini"
      ${apply-settings true keepassxc-enforced}
      ${apply-settings false keepassxc-defaults}
      ${lib.optionalString fingerprint "${sixos-finger-agent}/bin/sixos-finger-agent &"}
      exec keepassxc "$@"
    '';
  };

  # Starts KeePassXC if a program wants a password while it isn't running.
  secrets-service = p.linkFarm "sixos-secrets-service" {
    "share/dbus-1/services/org.freedesktop.secrets.service" =
      p.writeText "org.freedesktop.secrets.service" ''
        [D-BUS Service]
        Name=org.freedesktop.secrets
        Exec=${sixos-secrets}/bin/sixos-secrets
      '';
  };

  # Portals: how programs ask for a file, a screenshot or a shared screen. wlr
  # does screenshots and sharing, termfilechooser opens files with nnn, and
  # luminous answers "light or dark?". There is no GTK backend, so "Open
  # with..." dialogs and printing from sandboxed programs don't work. To get
  # them, add xdg-desktop-portal-gtk below and `default=gtk` in
  # mango-portals.conf.

  # GTK 3 and 4 each warn about the other's settings, so each gets its own
  # file. Your ~/.config/gtk-3.0/settings.ini wins over these.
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

  # patched so that a browser can share a single window
  xdpw = p.xdg-desktop-portal-wlr.overrideAttrs (o: {
    patches = (o.patches or [ ]) ++ [
      ../../patches/xdg-desktop-portal-wlr/0001-restore-a-shared-window.patch
    ];
  });

  # In nixpkgs' builds, these backends look for a system-wide config only
  # inside their own store path. So we name the file on the command line, in
  # our own copies of their D-Bus service files. hiPrio makes ours win over
  # theirs. XDPW_PERSIST_MODE stops browsers from asking twice for one share.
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
    # RUST_LOG: it warns about a missing systemd every few seconds
    "share/dbus-1/services/org.freedesktop.impl.portal.desktop.luminous.service" =
      p.writeText "luminous.service" ''
        [D-BUS Service]
        Name=org.freedesktop.impl.portal.desktop.luminous
        Exec=${p.coreutils}/bin/env RUST_LOG=error ${p.xdg-desktop-portal-luminous}/libexec/xdg-desktop-portal-luminous
      '';
  });

  # Light or dark, for every program that asks. luminous only reads this file
  # from ~/.config, so the session puts it there once and then it's yours.
  # `color_scheme` must be "dark", "light" or "default"; anything else crashes
  # it.
  luminous-config = p.writeText "luminous-config.toml" ''
    # xdg-desktop-portal-luminous: what programs are told to look like.
    # Edit and save -- it is re-read at once, no rebuild and no restart.
    # color_scheme: "dark", "light" or "default" (no preference).  Nothing else.
    color_scheme = "dark"
  '';

  # The "what do you want to share?" menu. xdpw sends one line per screen and
  # window and expects one of those lines back; anything else means no. You
  # can pick from the list or click a screen or window.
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

  # Without a chooser named here, xdpw shares some screen without asking.
  wlr-config = p.writeText "xdg-desktop-portal-wlr.conf" ''
    [screencast]
    chooser_type=dmenu
    chooser_cmd=${sixos-await-mango} ${sixos-portal-choose}/bin/sixos-portal-choose
  '';

  # The file dialog, called by termfilechooser as
  #   sixos-filechooser multiple directory save path out debug terminal...
  # The chosen paths go into `out`, one per line. Upstream's nnn wrapper wants
  # kitty and can't overwrite a file. Choosing nothing must count as failure,
  # or the program waits for its dialog forever.
  sixos-filechooser = p.writeShellScript "sixos-filechooser" ''
    q="'\\'''"
    path=''${4//"$q"/"'"}
    rm -f -- "$5"
    ${sixos-await-mango} ${p.foot}/bin/foot --title=termfilechooser \
      ${sixos-filechooser-tui}/bin/sixos-filechooser-tui "$1" "$2" "$3" "$path" "$5"
    [ -s "$5" ]
  '';

  # The dialog itself. To open, you pick in nnn. To save, you edit a line that
  # already has the suggested name. (writeShellApplication's bash can't do
  # line editing, so this does its shellcheck by hand.)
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
      export PATH=${lib.makeBinPath [ nnn p.bashInteractive p.coreutils ]}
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

  # The session itself. Everything it starts runs as you and stops with mango.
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

  # nixpkgs' libinput asks systemd's libudev for keyboards and mice, and
  # without udevd that finds none. libudev-zero is a replacement that works
  # with mdevd.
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

  # freeze the screen, select an area, annotate it in satty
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

    # nnn's preview opens without taking the focus from nnn
    windowrule=isopensilent:1,appid:nnn-preview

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

  # mango's default config, using our menu instead of rofi, plus our line
  mango-config = p.runCommand "mango-config.conf" { } ''
    sed -e 's|^bind=Alt,space,spawn,rofi -show drun$|bind=Alt,space,spawn,sixos-launcher|' \
        -e 's|layer_name:rofi$|layer_name:instantmenu|' \
        ${pk.mangowc.src}/assets/config.conf > $out
    grep -q 'spawn,sixos-launcher' $out    # upstream renamed the bind
    printf '\n# clipboard, screenshots, media keys, the menu (sixos-config: mixins/desktop)\nsource=/etc/mango/sixos.conf\n' >> $out
  '';

  xdg-config = p.linkFarm "sixos-xdg-config" ({
    # Only here to be copied to ~/.config and edited (see portal-services).
    "etc/xdg/xdg-desktop-portal-wlr/config" = wlr-config;
    "etc/xdg/xdg-desktop-portal-termfilechooser/config" = filechooser-config;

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

    "etc/xdg/gtk-3.0/settings.ini" = gtk3-settings;
    "etc/xdg/gtk-4.0/settings.ini" = gtk4-settings;

    # nnn's own .desktop file asks for a terminal, which xdg-open ignores
    "share/applications/sixos-files.desktop" = p.writeText "sixos-files.desktop" ''
      [Desktop Entry]
      Type=Application
      Name=Files
      GenericName=File Manager
      Comment=Browse files with nnn
      Exec=${p.foot}/bin/foot --title=files ${nnn}/bin/nnn %f
      Icon=nnn
      Terminal=false
      MimeType=inode/directory;
      Categories=System;FileTools;FileManager;
      Keywords=file;manager;browser;nnn;folder;directory;
      StartupWMClass=files
    '';
  } // {
    # which program opens what
    "etc/xdg/mimeapps.list" = p.writeText "mimeapps.list" (''
      [Default Applications]
      inode/directory=sixos-files.desktop
      image/png=imv-dir.desktop
      image/jpeg=imv-dir.desktop
      image/gif=imv-dir.desktop
      image/webp=imv-dir.desktop
      image/bmp=imv-dir.desktop
      image/tiff=imv-dir.desktop
      image/svg+xml=imv-dir.desktop
      image/avif=imv-dir.desktop
      image/heif=imv-dir.desktop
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
    nnn                   # the file manager, and the file picker (`sixos-filechooser`)
  ] ++ lib.optionals keepassxc [
    sixos-secrets       # KeePassXC, with the settings the Secret Service needs
    secrets-service     # ... and what starts it when something asks for a secret
  ] ++ (with p; [
    foot                    # terminal   (Alt+Return)
    mesa                    # GPU drivers
    xdg-desktop-portal xdpw
    xdg-desktop-portal-termfilechooser   # the FileChooser portal, answered by nnn
    xdg-desktop-portal-luminous          # Settings (light/dark), Access, RemoteDesktop
    imv                     # shows pictures
    trash-cli               # trash-restore, trash-empty: what nnn threw away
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
