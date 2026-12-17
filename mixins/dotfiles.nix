# Config files: what happens to ~/.config/<program>. Each program gets one of
# three modes, from a line in a host's or a profile's `mixins`:
#   (dotfile "foot" "untracked")  not ours: ~/.config/foot is a normal folder.
#                                 The default, for every program not listed.
#   (dotfile "foot" "locked")     a read-only copy of dotfiles/foot. Changes
#                                 need `sixos-rebuild switch`, so root.
#                                 @nickname@ and such are filled in, from
#                                 personal/variables.nix.
#   (dotfile "foot" "live")       dotfiles/foot in /etc/sixos itself: edit it
#                                 from either path, without root or a rebuild.
#                                 Rolling back the system doesn't undo that.
# The last line for a program wins, so a host can override a profile. A program
# that isn't installed gets no link, whatever its mode.
#
# If you already have files in ~/.config/<program>, they're moved to
# <program>.before-dotfiles. zsh's .zshrc is also linked to ~/.zshrc.
#
# Setting: dotfiles-root  tracked programs root gets too (default [ "helix" ]).
# Always locked: root must not run config that you can edit without a password.
{ lib, name, settings, dotfile-modes, personal, host, pkgs, desktop-pkgs, has-mixin, ... }:

let
  dir = ../dotfiles;
  programs = builtins.attrNames
    (lib.filterAttrs (_: type: type == "directory") (builtins.readDir dir));

  tracked = lib.attrNames (lib.filterAttrs (_: mode: mode != "untracked") dotfile-modes);
  missing = lib.subtractLists programs tracked;

  per-user = {
    ${settings.username} = tracked;
    root = lib.intersectLists (settings.dotfiles-root or [ "helix" ]) tracked;
  };

  clone = "/etc/sixos";
  user = u: host.users.${u} or (throw "hosts/${name}.nix: dotfiles: no user ${u}");
  home = u: (user u).home-directory or "/home/${u}";
  owner = u: "${toString (user u).uid}:${toString ((user u).gid or (user u).uid)}";

  bb = "${pkgs.busybox}/bin";

  # how to tell that a program is installed, if its command has another name
  commands = { helix = "hx"; };

  source = user: program:
    if user != "root" && dotfile-modes.${program} == "live"
    then "${clone}/dotfiles/${program}"
    else "/run/current-system/etc/dotfiles/${program}";

  link-one = user: program: ''
    link ${lib.escapeShellArg (home user)} ${owner user} ${program} ${lib.escapeShellArg (source user program)} ${commands.${program} or program}
  '' + lib.optionalString (program == "zsh") ''
    link-zshrc ${lib.escapeShellArg (home user)} ${owner user}
  '';

  # the copy in the system; a locked one gets its @variables@ filled in
  copy = program:
    let files = builtins.path { path = dir + "/${program}"; name = "dotfiles-${program}"; };
    in if dotfile-modes.${program} != "locked" then files
    else desktop-pkgs.runCommand "dotfiles-${program}" { } ''
      cp -r ${files} $out
      chmod -R u+w $out
      find $out -type f | while read -r f; do
        substituteInPlace "$f" ${lib.escapeShellArgs (lib.concatLists (lib.mapAttrsToList
          (key: v: [ "--replace-quiet" "@${key}@" (if builtins.isBool v then lib.boolToString v else toString v) ])
          personal))}
      done
      if grep -rnE '@[a-z]+(-[a-z]+)*@' $out; then
        echo "dotfiles/${program}: no such variable in mixins/personal/variables.nix (above)" >&2
        exit 1
      fi
    '';
in
assert missing == [ ] || throw "hosts/${name}.nix: dotfiles: no dotfiles/${builtins.head missing} in sixos-config";
{
  extra-configuration-links = lib.listToAttrs (map
    (program: lib.nameValuePair "etc/dotfiles/${program}" {
      __assign = copy program;
    })
    tracked) // {
    # run this again after a switch (base/sixos-rebuild.nix)
    "etc/redo-on-switch/dotfiles".__assign =
      pkgs.writeText "redo-dotfiles" "the dotfiles target links into home directories; re-run it on every switch\n";
  };

  # programs the dotfiles use
  sw.__input.paths.__append = with desktop-pkgs; lib.optionals (has-mixin "desktop") [
    awww        # mango's exec-once awww-daemon (wallpapers: `awww img FILE`)
  ];

  targets.dotfiles.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "dotfiles-up" ''
      #!${pkgs.runtimeShell}
      installed() { [ -e "/run/current-system/sw/bin/$1" ]; }
      # unlink LINK: only if it's one of ours
      unlink() {
        [ -L "$1" ] || return 0
        case $(${bb}/readlink "$1") in
          /run/current-system/etc/dotfiles/*|${clone}/dotfiles/*|.config/zsh/.zshrc) ${bb}/rm "$1" ;;
        esac
      }
      # link HOME UID:GID PROGRAM SOURCE COMMAND
      link() {
        h=$1 own=$2 p=$3 src=$4
        [ -d "$h" ] || return 0      # no home (yet)
        installed "$5" || { unlink "$h/.config/$p"; return 0; }
        # A live source that isn't there -- no clone at ${clone} on this
        # machine -- falls back to the copy in the generation, which always
        # is.  Better a read-only config than a dangling link.
        [ -e "$src" ] || src=/run/current-system/etc/dotfiles/$p
        if [ ! -d "$h/.config" ]; then
          ${bb}/mkdir -p "$h/.config" && ${bb}/chown "$own" "$h/.config"
        fi
        t="$h/.config/$p"
        if [ -e "$t" ] && [ ! -L "$t" ]; then
          ${bb}/mv "$t" "$t.before-dotfiles" || return 0
          echo "moved $t aside to $t.before-dotfiles"
        fi
        ${bb}/ln -sfn "$src" "$t"
        ${bb}/chown -h "$own" "$t"
      }
      # link-zshrc HOME UID:GID
      # Only for finding it: zsh itself reads ~/.config/zsh/.zshrc (zsh.nix).
      link-zshrc() {
        t="$1/.zshrc"
        [ -d "$1" ] || return 0
        installed zsh || { unlink "$t"; return 0; }
        if [ -e "$t" ] && [ ! -L "$t" ]; then
          ${bb}/mv "$t" "$t.before-dotfiles" || return 0
          echo "moved $t aside to $t.before-dotfiles"
        fi
        ${bb}/ln -sfn .config/zsh/.zshrc "$t"
        ${bb}/chown -h "$2" "$t"
      }
      # unlink-old HOME TRACKED...: remove our links to programs that are no
      # longer tracked. Only links are touched, never files.
      unlink-old() {
        h=$1; shift
        for t in "$h"/.config/*; do
          case " $* " in *" ''${t##*/} "*) ;; *) unlink "$t" ;; esac
        done
        case " $* " in *" zsh "*) ;; *) unlink "$h/.zshrc" ;; esac
      }
      ${lib.concatStrings (lib.mapAttrsToList (user: ps: "unlink-old ${lib.escapeShellArgs ([ (home user) ] ++ ps)}\n") per-user)}
      ${lib.concatStrings (lib.concatLists (lib.mapAttrsToList (user: ps: map (link-one user) ps) per-user))}
      true
    '';
    passthru.after = [ host.targets.mounts."" ];
  };

}
