# The menu (Super+A) and everything in it. Each entry is a small program of
# its own that you can also run in a terminal:
#   sixos-launcher, sixos-run, sixos-open      start a program, open a file
#   sixos-clipboard, sixos-emoji, sixos-pass   copy something
#   sixos-windows, sixos-layout                find and arrange windows
#   sixos-brightness, sixos-volume, sixos-tint sliders
#   sixos-session, sixos-lock, sixos-idle      lock, log out, power off
#   sixos-power-profile                        laptops only
# The keys are at the end of this file. The menu itself is instantmenu, which
# works like dmenu: items in, choice out.
{ lib
, p                     # desktop-pkgs
, instantmenu           # ../packages.nix's instantmenu 5.2.4
, mangowc               # ../packages.nix's mango, for `mmsg`
, laptop                # include the laptop-only utilities (menu-laptop)
, idle                  # { lock, screen-off } in minutes, 0 = off
, keepassxc             # the host has KeePassXC (the `apps` mixin)
, keepassxc-database    # a .kdbx path, or null: look for one under $HOME
, fingerprint           # the host has a fingerprint reader (the `fingerprint` mixin)
}:

let
  # doas compares this path with its rules literally, so both use this one,
  # which doesn't change when the system is rebuilt.
  sw-bin = "/run/current-system/sw/bin";

  idle-on = idle.lock > 0 || idle.screen-off > 0;

  # --- Lists built once, at build time ---

  # Unicode's own list of every emoji
  emoji-test = p.fetchurl {
    url = "https://unicode.org/Public/emoji/16.0/emoji-test.txt";
    hash = "sha256-JPDFNOhs8ULiSWlT6PDkaj5wI5KRHt3NKcbM7YUTlpc=";
  };

  emoji-items = p.runCommand "sixos-emoji-items" { } ''
    ${p.gawk}/bin/awk -f ${./emoji-items.awk} ${emoji-test} > $out
    test -s $out
  '';

  kaomoji-items = p.runCommand "sixos-kaomoji-items" { } ''
    ${p.gawk}/bin/awk -f ${./kaomoji-items.awk} ${./kaomoji.txt} > $out
    test -s $out
  '';

  menu-items = p.writeText "sixos-menu-items" (lib.concatStringsSep "\n" ([
    "{heading blue icon=codrocket} Programs"
    ''{icon=codrocket value=launcher match="apps desktop drun start"} Launcher''
    ''{icon=codterminal value=run match="binary command path"} Run a command''
    ''{icon=codfolderopened value=open match="file with"} Open a file with ...''
    "{heading green icon=codsmiley} Text"
    ''{icon=faclipboard value=clipboard match="history cliphist paste"} Clipboard history''
    "{icon=codsmiley value=emoji} Emoji"
    ''{icon=fafacesmilewink value=kaomoji match="shrug lenny ascii"} Kaomoji''
  ] ++ lib.optional keepassxc
    ''{icon=codkey value=pass match="password keepassxc secret"} Passwords''
  ++ [
    "{heading yellow icon=codwindow} Windows"
    ''{icon=codwindow value=windows match="switch jump scratchpad hidden"} Jump to a window''
    ''{icon=codlayers value=layout match="workspace preset save restore"} Window layouts''
    "{heading blue icon=fasun} Sliders"
    ''{icon=fasun value=brightness match="screen backlight dim"} Brightness''
    ''{icon=favolumeup value=volume match="sound audio sink loud"} Volume''
    ''{icon=fathermometerhalf value=tint match="colour color temperature red night warm"} Tint''
    "{heading red icon=fapoweroff} System"
  ] ++ lib.optional laptop
    ''{icon=fabattery3 value=power-profile match="battery performance cpu"} Power profile''
  ++ [
    ''{icon=fapoweroff value=session match="lock logout suspend reboot shutdown"} Lock, log out, power off ...''
  ]));

  session-items = p.writeText "sixos-session-items" ''
    {icon=codlock value=lock match="screen saver blank"} Lock the screen
    {icon=codsignout value=logout match="quit exit mango session"} Log out
    {icon=famoon value=suspend match="sleep ram"} Suspend
    {icon=codrefresh value=reboot match="restart"} Reboot
    {red icon=fapoweroff value=poweroff match="shutdown halt"} Power off
  '';

  power-profile-items = p.writeText "sixos-power-profile-items" ''
    {icon=farocket value=performance match="fast turbo plugged in"} Performance
    {icon=fascalebalanced value=balanced match="default middle"} Balanced
    {icon=faleaf value=power-saver match="battery quiet slow"} Power saver
  '';

  # --- Starting programs ---

  # `sixos-desktop list` prints every installed program, one per line;
  # `sixos-desktop exec FILE [ARG]` starts one.
  sixos-desktop = p.writeShellApplication {
    name = "sixos-desktop";
    runtimeInputs = with p; [ gawk findutils coreutils gnused util-linux ];
    text = ''
      # the applications directories, yours first, as XDG asks
      dirs() {
        printf '%s\n' "''${XDG_DATA_HOME:-$HOME/.local/share}/applications"
        printf '%s\n' "''${XDG_DATA_DIRS:-/run/current-system/sw/share}" \
          | tr ':' '\n' | sed 's|$|/applications|'
      }

      list() {
        local files
        files=$(dirs | while read -r dir; do
          [ -d "$dir" ] || continue
          find -L "$dir" -maxdepth 3 -name '*.desktop' -type f
        done)
        [ -n "$files" ] || return 0
        # The same program is often installed twice (yours and the
        # system's); the first file with a given name wins, which is XDG's
        # rule too.
        printf '%s\n' "$files" \
          | xargs -d '\n' -r awk -f ${./desktop-entries.awk} \
          | awk -F'\t' '{ id = $1; sub(/.*\//, "", id); if (!seen[id]++) print }'
      }

      # Start a .desktop file, with a file of your own as its argument.  Its
      # Exec= is a command line with field codes in it (%f %u %i ...); they
      # are dropped and the argument is passed as one more argument instead
      # of being substituted in, so a path with a space or a quote in it
      # stays one argument.  (Every entry that takes a file has its
      # placeholder last, so this comes to the same thing.)
      start() {
        local entry file line command terminal
        entry=$1
        file=''${2:-}
        line=$(awk -f ${./desktop-entries.awk} "$entry")
        if [ -z "$line" ]; then
          echo "sixos-desktop: $entry: not a program (no Exec=)" >&2
          return 1
        fi
        command=$(printf '%s' "$line" | cut -f3 | sed 's/%[a-zA-Z]//g')
        terminal=$(printf '%s' "$line" | cut -f4)
        # Terminal=true: a program that wants a terminal of its own
        if [ "$terminal" = 1 ]; then
          command="''${TERMINAL:-foot} $command"
        fi
        # setsid, so what is started outlives the menu that started it
        if [ -n "$file" ]; then
          setsid sh -c "$command \"\$1\"" sixos-desktop "$file" &
        else
          setsid sh -c "$command" &
        fi
      }

      case "''${1:-}" in
        list) list ;;
        exec) shift
              if [ $# -lt 1 ]; then
                echo "usage: sixos-desktop exec FILE [ARG]" >&2
                exit 2
              fi
              start "$@" ;;
        *) echo "usage: sixos-desktop list | exec FILE [ARG]" >&2; exit 2 ;;
      esac
    '';
  };


  # every program with a menu entry, the ones you use most first
  sixos-launcher = p.writeShellApplication {
    name = "sixos-launcher";
    runtimeInputs = with p; [ gawk ] ++ [ instantmenu sixos-desktop ];
    text = ''
      # An item's `value=` is the path of its .desktop file, so the label can
      # be anything; `match=` adds the entry's Comment, GenericName and
      # Keywords to what a search finds it by.  A malformed metadata block
      # makes the whole line literal and an empty `match=` is malformed, so
      # an entry with none of those words gets no `match=` at all.
      items() {
        sixos-desktop list | awk -F'\t' '
          $5 != "1" { next }                      # NoDisplay or Hidden
          {
            value = $1
            gsub(/\\/, "\\\\", value); gsub(/"/, "\\\"", value)
            words = $8
            gsub(/["{}]/, " ", words)
            if (words == "")
              printf "{value=\"%s\"} %s\n", value, $2
            else
              printf "{value=\"%s\" match=\"%s\"} %s\n", value, words, $2
          }'
      }

      choice=$(items | instantmenu -l 12 -r -p 'run' --frecency-cache launcher) || exit 0
      [ -n "$choice" ] || exit 0
      sixos-desktop exec "$choice"
    '';
  };

  # any program on PATH, by name
  sixos-run = p.writeShellApplication {
    name = "sixos-run";
    runtimeInputs = with p; [ coreutils util-linux ] ++ [ instantmenu ];
    text = ''
      command=$(instantmenu_path | instantmenu -l 12 -p 'run' --frecency-cache run) || exit 0
      [ -n "$command" ] || exit 0
      setsid sh -c "$command" &
    '';
  };

  # Open a file with a program you pick, the suitable ones first.
  sixos-open = p.writeShellApplication {
    name = "sixos-open";
    runtimeInputs = with p; [ gawk file xdg-utils libnotify ] ++ [ instantmenu sixos-desktop ];
    text = ''
      file=''${1:-}
      if [ -z "$file" ]; then
        file=$(instantmenu --input-only -p 'open' --placeholder 'a path, or ~/a/path') || exit 0
      fi
      [ -n "$file" ] || exit 0
      # a path you typed may start with ~/, which no shell expanded for us
      # (the tilde is a variable so that shellcheck doesn't read the pattern
      # below as a tilde of ours that won't expand)
      tilde='~'
      case $file in "$tilde"/*) file="$HOME/''${file#"$tilde"/}" ;; esac
      if [ ! -e "$file" ]; then
        notify-send 'sixos-open' "no such file: $file"
        exit 1
      fi

      # xdg-mime knows the type from the name and the file's first bytes;
      # `file` is the fallback when it has nothing to say.
      mime=$(xdg-mime query filetype "$file" 2>/dev/null || true)
      [ -n "$mime" ] || mime=$(file -b --mime-type "$file" || true)

      items() {
        sixos-desktop list | awk -F'\t' -v mime="$mime" -v name="''${file##*/}" '
          function item(line,   f, value, words) {
            split(line, f, "\t")
            value = f[1]
            gsub(/\\/, "\\\\", value); gsub(/"/, "\\\"", value)
            words = f[8]
            gsub(/["{}]/, " ", words)
            if (words == "")
              printf "{value=\"%s\"} %s\n", value, f[2]
            else
              printf "{value=\"%s\" match=\"%s\"} %s\n", value, words, f[2]
          }
          {
            # MimeType= is a semicolon-separated list
            if (mime != "" && index(";" $6 ";", ";" mime ";") > 0) matching[++n] = $0
            else if ($5 == "1") other[++m] = $0
          }
          END {
            if (n > 0) {
              printf "{heading blue} %s  (%s)\n", name, mime
              for (i = 1; i <= n; i++) item(matching[i])
            }
            if (m > 0) {
              printf "{heading} every other program\n"
              for (i = 1; i <= m; i++) item(other[i])
            }
          }'
      }

      choice=$(items | instantmenu -l 12 -r -p 'open with' --frecency-cache open) || exit 0
      [ -n "$choice" ] || exit 0
      sixos-desktop exec "$choice" "$file"
    '';
  };

  # --- Clipboard, emoji, passwords ---

  sixos-clipboard = p.writeShellApplication {
    name = "sixos-clipboard";
    runtimeInputs = with p; [ cliphist wl-clipboard ] ++ [ instantmenu ];
    text = ''
      chosen=$(cliphist list | instantmenu -l 12 -p 'clipboard') || exit 0
      [ -n "$chosen" ] || exit 0
      printf '%s\n' "$chosen" | cliphist decode | wl-copy
    '';
  };

  # Copies the emoji and types it into the window you were in. Alt+C only
  # copies.
  sixos-emoji = p.writeShellApplication {
    name = "sixos-emoji";
    runtimeInputs = with p; [ wl-clipboard wtype libnotify gnused ] ++ [ instantmenu ];
    text = ''
      case "''${1:-emoji}" in
        emoji)   items=${emoji-items};   prompt=emoji;   cache=emoji ;;
        kaomoji) items=${kaomoji-items}; prompt=kaomoji; cache=kaomoji ;;
        *) echo "usage: sixos-emoji [emoji|kaomoji]" >&2; exit 2 ;;
      esac

      # --bind puts the key that was pressed on the first line of the output
      # and the chosen value on the next one; plain Return leaves that first
      # line empty.
      out=$(instantmenu -l 12 -r -p "$prompt" --frecency-cache "$cache" \
              --bind 'alt-c:copy only' < "$items") || exit 0
      key=$(printf '%s\n' "$out" | sed -n 1p)
      text=$(printf '%s\n' "$out" | sed -n 2p)
      [ -n "$text" ] || exit 0

      printf '%s' "$text" | wl-copy
      if [ "$key" = 'alt-c' ]; then
        notify-send "$text" 'copied'
      else
        # wtype types it through the virtual keyboard protocol, so it lands
        # in the window that had the focus before the menu opened
        wtype -- "$text" || notify-send "$text" 'copied (typing it failed)'
      fi
    '';
  };

  # Copies a password from KeePassXC for 45 seconds. Alt+U copies the user
  # name instead.
  sixos-pass = p.writeShellApplication {
    name = "sixos-pass";
    # p.keepassxc, because plain `keepassxc` is this file's true/false
    # argument
    runtimeInputs = [ p.keepassxc instantmenu ] ++ (with p; [
      wl-clipboard cliphist libnotify coreutils findutils gnugrep gnused
    ]);
    text = ''
      database=${
        if keepassxc-database != null then lib.escapeShellArg keepassxc-database
        else ''"$(find -L "$HOME" -maxdepth 4 -name '*.kdbx' -not -path '*/.*' 2>/dev/null | head -n 1)"''
      }
      if [ -z "$database" ] || [ ! -f "$database" ]; then
        notify-send 'KeePassXC' 'no .kdbx database found (menu-keepassxc-database)'
        exit 1
      fi

      password=$(instantmenu --input-only --password -p "''${database##*/}") || exit 0
      [ -n "$password" ] || exit 0

      # `ls -R -f` lists every entry with its full path; the lines that end
      # in a slash are groups, not entries.
      entries=$(printf '%s\n' "$password" \
        | keepassxc-cli ls -q -R -f "$database" 2>/dev/null | grep -v '/$' || true)
      if [ -z "$entries" ]; then
        notify-send 'KeePassXC' 'wrong password, or no entries'
        exit 1
      fi

      out=$(printf '%s\n' "$entries" \
        | instantmenu -l 12 -r -p 'password' --frecency-cache keepassxc \
            --bind 'alt-u:user name') || exit 0
      key=$(printf '%s\n' "$out" | sed -n 1p)
      entry=$(printf '%s\n' "$out" | sed -n 2p)
      [ -n "$entry" ] || exit 0

      case $key in
        'alt-u') attribute=UserName; what='user name' ;;
        *)       attribute=Password; what='password' ;;
      esac

      secret=$(printf '%s\n' "$password" \
        | keepassxc-cli show -q -s -a "$attribute" "$database" "$entry" 2>/dev/null || true)
      if [ -z "$secret" ]; then
        notify-send 'KeePassXC' "$entry has no $what"
        exit 1
      fi

      printf '%s' "$secret" | wl-copy
      notify-send 'KeePassXC' "$entry: $what copied, cleared in 45 s"

      # The clipboard history would otherwise keep the password for good
      # (cliphist stores every copy), so it is taken out of there at once,
      # and off the clipboard itself after 45 seconds -- unless something
      # else has been copied since, which is already a clipboard without
      # the password in it.
      (
        sleep 1
        cliphist delete-query "$secret" >/dev/null 2>&1 || true
        sleep 44
        if [ "$(wl-paste --no-newline 2>/dev/null || true)" = "$secret" ]; then
          wl-copy --clear
        fi
      ) >/dev/null 2>&1 &
    '';
  };

  # --- Windows ---

  # every window, including hidden ones
  sixos-windows = p.writeShellApplication {
    name = "sixos-windows";
    runtimeInputs = with p; [ jq ] ++ [ instantmenu mangowc ];
    text = ''
      clients=$(mmsg get all-clients)

      # jq writes the items: the window's id is what the menu prints, the
      # label is the program and the window's title.  The metadata block
      # comes first, so a title may start with anything.
      # (a title is one line of the menu, so a stray newline or tab in one
      # becomes a space)
      visible=$(printf '%s' "$clients" | jq -r '
        .clients[] | select((.is_minimized or .is_scratchpad) | not)
        | "{value=\(.id)} \(.appid // "?")  \(.title // "" | gsub("[\\n\\t]"; " "))"')
      hidden=$(printf '%s' "$clients" | jq -r '
        .clients[] | select(.is_minimized or .is_scratchpad)
        | "{value=\(.id) yellow} \(.appid // "?")  \(.title // "" | gsub("[\\n\\t]"; " "))"')

      items() {
        if [ -n "$visible" ]; then
          printf '{heading blue icon=codwindow} Windows\n'
          printf '%s\n' "$visible"
        fi
        if [ -n "$hidden" ]; then
          printf '{heading yellow icon=codmultiplewindows} Hidden in the scratchpad\n'
          printf '%s\n' "$hidden"
        fi
        printf '{heading} Scratchpad\n'
        printf '{icon=codchevrondown value=:hide} Hide the focused window\n'
        printf '{icon=codmultiplewindows value=:toggle} Show or hide the scratchpad\n'
      }

      choice=$(items | instantmenu -l 12 -r -p 'windows') || exit 0
      case $choice in
        "")        exit 0 ;;
        ':hide')   mmsg dispatch minimized >/dev/null ;;
        ':toggle') mmsg dispatch toggle_scratchpad >/dev/null ;;
        *)         mmsg dispatch focusid "client,$choice" >/dev/null ;;
      esac
    '';
  };

  # Saves which windows are where and puts them back later, starting what
  # isn't running. A layout is a plain text file you can edit, in
  # ~/.local/share/sixos/layouts, with tab-separated lines:
  #   active  <tag>
  #   layout  <tag>  <mango layout name>
  #   client  <tag>  <appid>  float|tile  <x> <y> <width> <height>  <.desktop file or ->
  sixos-layout = p.writeShellApplication {
    name = "sixos-layout";
    runtimeInputs = with p; [ jq gawk coreutils findutils gnugrep gnused libnotify ]
      ++ [ instantmenu mangowc sixos-desktop ];
    text = ''
      dir="''${XDG_DATA_HOME:-$HOME/.local/share}/sixos/layouts"
      tab=$(printf '\t')

      # Which .desktop file starts a window with this appid: the entry whose
      # StartupWMClass is the appid, or whose file is named after it.  With
      # neither, the layout can still place the window when it is running.
      desktop_for() {
        sixos-desktop list | awk -F'\t' -v appid="$1" '
          BEGIN { want = tolower(appid) }
          {
            id = $1; sub(/.*\//, "", id); sub(/\.desktop$/, "", id)
            if (tolower($7) == want || tolower(id) == want) { print $1; exit }
          }'
      }

      save() {
        local name=$1 monitor layouts tag symbol layout_name entry
        local appid float x y width height
        mkdir -p "$dir"
        monitor=$(mmsg get all-monitors | jq -c '.monitors[0]')
        layouts=$(mmsg get layouts)

        : > "$dir/$name.new"
        printf 'active\t%s\n' \
          "$(printf '%s' "$monitor" | jq -r '.active_tags[0] // 1')" >> "$dir/$name.new"

        # mango reports a workspace's layout by its symbol and takes a name
        # in `setlayout`, so the symbols go back through `get layouts`.
        printf '%s' "$monitor" \
          | jq -r '.tags[] | select(.client_count > 0) | [.index, .layout] | @tsv' \
          | while IFS="$tab" read -r tag symbol; do
              layout_name=$(printf '%s' "$layouts" | jq -r --arg s "$symbol" \
                'first(.layouts[] | select(.symbol == $s) | .name) // empty')
              [ -n "$layout_name" ] || continue
              printf 'layout\t%s\t%s\n' "$tag" "$layout_name" >> "$dir/$name.new"
            done

        # A field is never left empty: with IFS a tab, `read` would treat two
        # tabs in a row as one and every field after it would shift.
        #
        # Sorted by workspace, because `restore` walks the file in order and
        # mango's `tag_gather=1` (which dotfiles/mango/config.conf sets)
        # compacts occupied workspaces to 1..k as windows move: filling them
        # in ascending order is then the only order that ends up where the
        # layout says.
        mmsg get all-clients | jq -r '
          .clients[] | select(.is_minimized == false and .is_scratchpad == false)
          | [ (.tags[0] // 1), (.appid // "unknown"),
              (if .is_floating then "float" else "tile" end),
              .x, .y, .width, .height ] | @tsv' \
          | sort -t"$tab" -k1,1n -s \
          | while IFS="$tab" read -r tag appid float x y width height; do
              entry=$(desktop_for "$appid")
              printf 'client\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
                "$tag" "$appid" "$float" "$x" "$y" "$width" "$height" "''${entry:--}" \
                >> "$dir/$name.new"
            done

        mv "$dir/$name.new" "$dir/$name"
        notify-send 'sixos-layout' "saved $name ($(grep -c '^client' "$dir/$name") windows)"
      }

      # The windows mango has right now, and the ones this restore has
      # already used: two windows of the same program must not both end up
      # on the first one's workspace.
      snapshot=""
      claimed=""

      pick() {
        local candidate
        for candidate in $(printf '%s' "$snapshot" \
          | jq -r --arg a "$1" '.clients[] | select(.appid == $a) | .id'); do
          case " $claimed " in *" $candidate "*) continue ;; esac
          printf '%s' "$candidate"
          return 0
        done
      }

      place() {
        local tag=$1 appid=$2 float=$3 x=$4 y=$5 width=$6 height=$7 entry=$8 id
        id=$(pick "$appid")
        if [ -z "$id" ] && [ "$entry" != '-' ] && [ -e "$entry" ]; then
          sixos-desktop exec "$entry"
          # a program can take a few seconds to draw its first window
          for _ in $(seq 60); do
            sleep 0.25
            snapshot=$(mmsg get all-clients)
            id=$(pick "$appid")
            [ -n "$id" ] && break
          done
        fi
        if [ -z "$id" ]; then
          echo "sixos-layout: no window for $appid" >&2
          return 0
        fi
        claimed="$claimed $id"
        mmsg dispatch "tagsilent,$tag" "client,$id" >/dev/null
        if [ "$float" = float ]; then
          # movewin makes a tiled window float by itself, so these two are
          # everything a floating window needs
          mmsg dispatch "movewin,$x,$y" "client,$id" >/dev/null
          mmsg dispatch "resizewin,$width,$height" "client,$id" >/dev/null
        fi
      }

      restore() {
        local name=$1 active="" kind f1 f2 f3 f4 f5 f6 f7 f8
        if [ ! -f "$dir/$name" ]; then
          notify-send 'sixos-layout' "no layout called $name"
          exit 1
        fi
        snapshot=$(mmsg get all-clients)
        while IFS="$tab" read -r kind f1 f2 f3 f4 f5 f6 f7 f8; do
          case $kind in
            active) active=$f1 ;;
            # a layout belongs to a workspace and mango only sets the one in
            # view, so each of them comes up for a moment
            layout) mmsg dispatch "view,$f1" >/dev/null
                    mmsg dispatch "setlayout,$f2" >/dev/null ;;
            client) place "$f1" "$f2" "$f3" "$f4" "$f5" "$f6" "$f7" "$f8" ;;
            *) ;;
          esac
        done < "$dir/$name"
        if [ -n "$active" ]; then
          mmsg dispatch "view,$active" >/dev/null
        fi
        notify-send 'sixos-layout' "restored $name"
      }

      saved() {
        find "$dir" -maxdepth 1 -type f -not -name '*.new' -printf '%f\n' 2>/dev/null | sort
      }

      valid_name() {
        case ''${1:-} in
          "" | *'/'* | .*)
            notify-send 'sixos-layout' "not a name for a layout: ''${1:-}"
            return 1 ;;
          *) return 0 ;;
        esac
      }

      menu() {
        local out key choice name
        mkdir -p "$dir"

        items() {
          local name
          if [ -n "$(saved)" ]; then
            printf '{heading blue icon=codlayers} Saved layouts\n'
            saved | while read -r name; do
              printf '{value="%s"} %s  (%s windows)\n' \
                "$name" "$name" "$(grep -c '^client' "$dir/$name")"
            done
          fi
          printf '{heading} Alt+D deletes the layout you pick\n'
          printf '{icon=codsave value=:save} Save the windows as ...\n'
        }

        out=$(items | instantmenu -l 10 -r -p 'layouts' --bind 'alt-d:delete') || exit 0
        key=$(printf '%s\n' "$out" | sed -n 1p)
        choice=$(printf '%s\n' "$out" | sed -n 2p)
        [ -n "$choice" ] || exit 0

        if [ "$key" = 'alt-d' ]; then
          [ "$choice" = ':save' ] && exit 0
          valid_name "$choice" || exit 1
          rm -f "$dir/$choice"
          notify-send 'sixos-layout' "deleted $choice"
          exit 0
        fi

        case $choice in
          ':save')
            name=$(instantmenu --input-only -p 'save as' --placeholder 'a name') || exit 0
            valid_name "$name" || exit 1
            save "$name" ;;
          *) restore "$choice" ;;
        esac
      }

      case "''${1:-menu}" in
        menu)    menu ;;
        list)    saved ;;
        save)    valid_name "''${2:-}" && save "$2" ;;
        restore) valid_name "''${2:-}" && restore "$2" ;;
        delete)  valid_name "''${2:-}" && rm -f "$dir/$2" ;;
        *) echo "usage: sixos-layout [menu | list | save NAME | restore NAME | delete NAME]" >&2
           exit 2 ;;
      esac
    '';
  };

  # --- Sliders ---

  # Changes apply while you drag; Return and Escape both just close the bar.

  # Stops at 1%, so you can't slide the screen off and lose the slider.
  sixos-brightness = p.writeShellApplication {
    name = "sixos-brightness";
    runtimeInputs = with p; [ brightnessctl gawk ] ++ [ instantmenu ];
    text = ''
      current=$(brightnessctl -m | awk -F, '{ gsub("%", "", $4); print $4 }')
      instantmenu slide -p brightness --min 1 --max 100 --value "''${current:-50}" \
        --command 'brightnessctl --quiet set {}%' >/dev/null || true
    '';
  };

  # up to 150%, like the volume keys
  sixos-volume = p.writeShellApplication {
    name = "sixos-volume";
    runtimeInputs = with p; [ wireplumber gawk ] ++ [ instantmenu ];
    text = ''
      current=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ | awk '{ printf "%d", $2 * 100 }')
      instantmenu slide -p volume --min 0 --max 150 --value "''${current:-50}" \
        --command 'wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ {}%' >/dev/null || true
    '';
  };

  # Colour temperature; 6500 is neutral. The tint lasts only as long as the
  # program that set it, so this leaves wl-gammarelay-rs running.
  sixos-tint = p.writeShellApplication {
    name = "sixos-tint";
    runtimeInputs = with p; [ wl-gammarelay-rs dbus gawk coreutils ] ++ [ instantmenu ];
    text = ''
      bus=(dbus-send --session --print-reply=literal --dest=rs.wl-gammarelay /)

      # Start the daemon unless it is already on the bus, and wait for it to
      # claim the name before asking it anything.
      if ! "''${bus[@]}" org.freedesktop.DBus.Peer.Ping >/dev/null 2>&1; then
        wl-gammarelay-rs run >/dev/null 2>&1 &
        for _ in $(seq 1 50); do
          "''${bus[@]}" org.freedesktop.DBus.Peer.Ping >/dev/null 2>&1 && break
          sleep 0.1
        done
      fi

      current=$("''${bus[@]}" org.freedesktop.DBus.Properties.Get \
        string:rs.wl.gammarelay string:Temperature 2>/dev/null \
        | awk '{ print $NF }')

      instantmenu slide -p tint --min 1000 --max 6500 --value "''${current:-6500}" \
        --step 100 --big-step 500 \
        --command 'dbus-send --session --type=method_call --dest=rs.wl-gammarelay / org.freedesktop.DBus.Properties.Set string:rs.wl.gammarelay string:Temperature variant:uint16:{}' \
        >/dev/null || true
    '';
  };

  # --- Locking and power ---

  # swaylock. With a fingerprint reader, an empty password has to reach PAM,
  # because that's how you ask for the reader.
  sixos-lock = p.writeShellApplication {
    name = "sixos-lock";
    runtimeInputs = (with p; [ swaylock procps ]) ++ lib.optional keepassxc p.keepassxc;
    text = ''
      ${lib.optionalString keepassxc ''
        # Locking the screen locks the password database as well: it is the
        # keyring (../session.nix), it is left unlocked while you work so
        # that programs reading a password don't put a prompt on the screen,
        # and this is the boundary instead.  Every way of locking comes
        # through here -- the key, `menu-idle`'s timeout, and `sixos-session`
        # before it suspends -- so this one line covers all of them.  It is
        # before the pgrep below on purpose: a second Super+Shift+X while
        # swaylock is already up should still lock the database.
        keepassxc --lock >/dev/null 2>&1 || true
      ''}
      # one locker is enough, however often the key is pressed
      pgrep -x swaylock >/dev/null && exit 0
      exec swaylock --daemonize ${lib.optionalString (!fingerprint) "--ignore-empty-password "}\
        --color 1a1b26 --inside-color 24283b --inside-ver-color 24283b \
        --ring-color 7aa2f7 --ring-ver-color 7aa2f7 --key-hl-color 9ece6a \
        --inside-wrong-color 1a1b26 --ring-wrong-color f7768e \
        --text-color c0caf5 --text-ver-color c0caf5 --text-wrong-color f7768e \
        --line-color 00000000 --line-ver-color 00000000 --line-wrong-color 00000000 \
        --separator-color 00000000 --indicator-radius 100 --indicator-thickness 8
    '';
  };

  # Locks and blanks the screen when you're away (`menu-idle`). It can't react
  # to suspend, because there's no logind to announce it, so sixos-session
  # locks first.
  sixos-idle = p.writeShellApplication {
    name = "sixos-idle";
    runtimeInputs = with p; [ swayidle wlopm procps ] ++ [ sixos-lock ];
    text = ''
      # a previous session's, if mango was killed
      pkill -x swayidle || true
      exec swayidle -w ${lib.concatStringsSep " " (
        lib.optionals (idle.lock > 0) [
          "timeout" (toString (idle.lock * 60)) "sixos-lock"
        ]
        ++ lib.optionals (idle.screen-off > 0) [
          "timeout" (toString (idle.screen-off * 60)) "'wlopm --off \"*\"'"
          "resume" "'wlopm --on \"*\"'"
        ])}
    '';
  };

  # The three things here that need root. doas allows exactly these three
  # without a password, since the login screen's F1 and F2 do too.
  sixos-power-do = p.writeShellApplication {
    name = "sixos-power-do";
    runtimeInputs = with p; [ doas coreutils ];
    text = ''
      action=''${1:-}
      case $action in
        poweroff | reboot | suspend) ;;
        *) echo "usage: sixos-power-do poweroff|reboot|suspend" >&2; exit 2 ;;
      esac

      # doas matches its rules against the command it is given, letter for
      # letter, so this has to be the path its rules name.
      if [ "$(id -u)" != 0 ]; then
        exec doas ${sw-bin}/sixos-power-do "$action"
      fi

      case $action in
        # s6-linux-init's own, in /run/init/bin (docs/services.md)
        poweroff) exec /run/init/bin/poweroff ;;
        reboot)   exec /run/init/bin/reboot ;;
        # suspend to RAM: no logind, so this is the kernel's own way in
        suspend)  sync; printf 'mem' > /sys/power/state ;;
      esac
    '';
  };

  sixos-session = p.writeShellApplication {
    name = "sixos-session";
    runtimeInputs = with p; [ coreutils ]
      ++ [ instantmenu mangowc sixos-lock sixos-power-do ];
    text = ''
      confirm() {
        local answer
        answer=$(printf '%s\n' \
          '{icon=codclose value=no} No, leave it' \
          '{icon=codcheck red value=yes} Yes' \
          | instantmenu -l 2 -r -p "$1") || return 1
        [ "$answer" = yes ]
      }

      choice=$(instantmenu -l 5 -r -p 'session' < ${session-items}) || exit 0
      case $choice in
        lock)     sixos-lock ;;
        logout)   confirm 'Log out of mango?' && mmsg dispatch quit >/dev/null ;;
        suspend)  sixos-lock; sleep 1; sixos-power-do suspend ;;
        reboot)   confirm 'Reboot?' && sixos-power-do reboot ;;
        poweroff) confirm 'Power off?' && sixos-power-do poweroff ;;
        *) exit 0 ;;
      esac
    '';
  };

  # --- Laptops only (menu-laptop) ---

  # Performance, balanced or power saver: writes to whichever of the kernel's
  # three power settings this machine has. ../default.nix makes them writable.
  sixos-power-profile = p.writeShellApplication {
    name = "sixos-power-profile";
    runtimeInputs = with p; [ coreutils libnotify ] ++ [ instantmenu ];
    text = ''
      platform=/sys/firmware/acpi/platform_profile

      governor_for() { case $1 in performance) echo performance ;; *) echo powersave ;; esac; }
      epp_for() {
        case $1 in
          performance) echo performance ;;
          balanced)    echo balance_performance ;;
          *)           echo power ;;
        esac
      }

      # The firmware's own names for the same three, best first; a machine
      # offers only some of them, and most offer none.
      platform_for() {
        local choices want
        choices=$(cat "''${platform}_choices" 2>/dev/null || true)
        [ -n "$choices" ] || return 0
        case $1 in
          performance) set -- performance balanced-performance balanced ;;
          balanced)    set -- balanced balanced-performance quiet ;;
          *)           set -- low-power quiet cool balanced ;;
        esac
        for want in "$@"; do
          case " $choices " in *" $want "*) printf '%s' "$want"; return 0 ;; esac
        done
      }

      current() {
        local value f
        if [ -r "$platform" ]; then
          value=$(cat "$platform")
          case $value in
            performance | balanced-performance) echo performance ;;
            low-power | quiet | cool)           echo power-saver ;;
            *)                                  echo balanced ;;
          esac
          return
        fi
        for f in /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference; do
          [ -r "$f" ] || continue
          case $(cat "$f") in
            performance)           echo performance ;;
            power | balance_power) echo power-saver ;;
            *)                     echo balanced ;;
          esac
          return
        done
        echo balanced
      }

      # " -- 72% discharging", for the heading; nothing without a battery
      battery() {
        local b
        for b in /sys/class/power_supply/BAT*; do
          [ -r "$b/capacity" ] || continue
          printf ' -- %s%% %s' "$(cat "$b/capacity")" \
            "$(tr '[:upper:]' '[:lower:]' < "$b/status" 2>/dev/null || true)"
          return
        done
      }

      apply() {
        local profile=$1 written=0 value f
        value=$(platform_for "$profile")
        if [ -n "$value" ] && [ -w "$platform" ]; then
          printf '%s' "$value" > "$platform" && written=1
        fi
        for f in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
          [ -w "$f" ] || continue
          printf '%s' "$(governor_for "$profile")" > "$f" && written=1
        done
        for f in /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference; do
          [ -w "$f" ] || continue
          printf '%s' "$(epp_for "$profile")" > "$f" && written=1
        done
        if [ "$written" = 0 ]; then
          notify-send 'power profile' \
            'nothing was writable: is the power-profile target up?'
          return 1
        fi
        notify-send 'power profile' "$profile"
      }

      items() {
        printf '{heading blue icon=fabattery3} Power profile%s\n' "$(battery)"
        cat ${power-profile-items}
      }

      choice=$(items | instantmenu -l 4 -r -p 'power' --preselect "$(current)") || exit 0
      [ -n "$choice" ] || exit 0
      apply "$choice"
    '';
  };

  # --- The menu that lists all of these ---

  sixos-menu = p.writeShellApplication {
    name = "sixos-menu";
    runtimeInputs = [
      instantmenu sixos-launcher sixos-run sixos-open sixos-clipboard
      sixos-emoji sixos-windows sixos-layout
      sixos-brightness sixos-volume sixos-tint
      sixos-session
    ]
    ++ lib.optional keepassxc sixos-pass
    ++ lib.optional laptop sixos-power-profile;
    text = ''
      # 19 is the longest this list gets (every heading, and both of the
      # optional entries); instantmenu draws only as many rows as there are
      # items, so a host with fewer still gets a menu that fits them exactly
      # rather than a padded one.
      choice=$(instantmenu -l 19 -r -p 'sixos' < ${menu-items}) || exit 0
      case $choice in
        launcher)      exec sixos-launcher ;;
        run)           exec sixos-run ;;
        open)          exec sixos-open ;;
        clipboard)     exec sixos-clipboard ;;
        emoji)         exec sixos-emoji ;;
        kaomoji)       exec sixos-emoji kaomoji ;;
        windows)       exec sixos-windows ;;
        layout)        exec sixos-layout ;;
        brightness)    exec sixos-brightness ;;
        volume)        exec sixos-volume ;;
        tint)          exec sixos-tint ;;
        session)       exec sixos-session ;;
      ${lib.optionalString keepassxc "  pass)          exec sixos-pass ;;"}
      ${lib.optionalString laptop "  power-profile) exec sixos-power-profile ;;"}
        *) exit 0 ;;
      esac
    '';
  };


  utilities = [
    instantmenu          # the menu itself, and `instantmenu_run`
    sixos-menu
    sixos-launcher
    sixos-run
    sixos-open
    sixos-desktop
    sixos-clipboard
    sixos-emoji
    sixos-windows
    sixos-layout
    sixos-brightness
    sixos-volume
    sixos-tint
    sixos-session
    sixos-lock
    sixos-power-do
  ]
  ++ lib.optional idle-on sixos-idle
  ++ lib.optional keepassxc sixos-pass
  ++ lib.optional laptop sixos-power-profile;

  # The keys. Your own ~/.config/mango/config.conf can override any of them.
  menu-conf = p.writeText "mango-menu.conf" (''
    # Added by sixos-config (mixins/desktop/menu), through the `source=` line
    # in /etc/mango/sixos.conf.  A bind of your own, in a config that
    # `source=`s that file first, wins over the ones here.

    # everything below, in one menu
    bind=SUPER,a,spawn,sixos-menu

    # starting programs
    bind=ALT,space,spawn,sixos-launcher
    bind=SUPER+SHIFT,Return,spawn,sixos-launcher
    bind=SUPER+SHIFT,o,spawn,sixos-open

    # text: the clipboard history, emoji, kaomoji
    bind=SUPER,v,spawn,sixos-clipboard
    bind=SUPER,e,spawn,sixos-emoji
    bind=SUPER+SHIFT,e,spawn,sixos-emoji kaomoji

    # windows: jump to one, or put a saved layout back
    bind=SUPER,w,spawn,sixos-windows
    bind=SUPER,s,spawn,sixos-layout

    # the sliders.  Super+F2..F4 are free, and holding Super is what tells
    # these apart from the bare XF86 keys above, which keep stepping
    # brightness and volume without putting anything on the screen.
    bind=SUPER,F2,spawn,sixos-brightness
    bind=SUPER,F3,spawn,sixos-volume
    bind=SUPER,F4,spawn,sixos-tint

    # the session
    bind=SUPER,x,spawn,sixos-session
    bind=SUPER+SHIFT,x,spawn,sixos-lock

    # the menu's own layer, so it zooms open the way rofi used to
    layerrule=animation_type_open:zoom,layer_name:instantmenu
    layerrule=animation_type_close:zoom,layer_name:instantmenu
  '' + lib.optionalString keepassxc ''

    # a password out of KeePassXC (the `apps` mixin)
    bind=SUPER,k,spawn,sixos-pass
    # the window of the KeePassXC that is already running -- it is the
    # keyring, started with the session (`secrets` in ../session.nix), and a
    # second `keepassxc` raises the first rather than starting another
    bind=SUPER+SHIFT,k,spawn,sixos-secrets
  '' + lib.optionalString laptop ''

    # the power profile (menu-laptop)
    bind=SUPER,b,spawn,sixos-power-profile
  '' + lib.optionalString idle-on ''

    # lock the screen after ${toString idle.lock} minutes of nothing
    # happening, turn the screens off after ${toString idle.screen-off}
    # (menu-idle; 0 means never)
    exec-once=sixos-idle
  '');

  # one rule per action, so the script can't be run with anything else
  doas-rules = map
    (action: "permit nopass :wheel cmd ${sw-bin}/sixos-power-do args ${action}")
    [ "poweroff" "reboot" "suspend" ];
in
{
  inherit menu-conf doas-rules;
  packages = utilities;
}
