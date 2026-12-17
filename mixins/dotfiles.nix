# Config files: what happens to ~/.config/<program>. Each program gets one of
# three modes, from a line in a host's or a profile's `mixins`:
#   (dotfile "foot" "untracked")  not ours: ~/.config/foot is a normal folder.
#                                 The default, for every program not listed.
#   (dotfile "foot" "locked")     a read-only copy of dotfiles/foot. Changes
#                                 need `sixos-rebuild switch`, so root.
#   (dotfile "foot" "live")       dotfiles/foot in /etc/sixos itself: edit it
#                                 from either path, without root or a rebuild.
#                                 Rolling back the system doesn't undo that.
# The last line for a program wins, so a host can override a profile.
#
# If you already have files in ~/.config/<program>, they're moved to
# <program>.before-dotfiles. zsh's .zshrc is also linked to ~/.zshrc.
#
# Setting: dotfiles-root  tracked programs root gets too (default [ "helix" ]).
# Always locked: root must not run config that you can edit without a password.
{ lib, name, settings, dotfile-modes, host, pkgs, desktop-pkgs, ... }:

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

  source = user: program:
    if user != "root" && dotfile-modes.${program} == "live"
    then "${clone}/dotfiles/${program}"
    else "/run/current-system/etc/dotfiles/${program}";

  link-one = user: program: ''
    link ${lib.escapeShellArg (home user)} ${owner user} ${program} ${lib.escapeShellArg (source user program)}
  '' + lib.optionalString (program == "zsh") ''
    link-zshrc ${lib.escapeShellArg (home user)} ${owner user}
  '';
in
assert missing == [ ] || throw "hosts/${name}.nix: dotfiles: no dotfiles/${builtins.head missing} in sixos-config";
{
  extra-configuration-links = lib.listToAttrs (map
    (program: lib.nameValuePair "etc/dotfiles/${program}" {
      __assign = builtins.path { path = dir + "/${program}"; name = "dotfiles-${program}"; };
    })
    tracked) // {
    # run this again after a switch (base/sixos-rebuild.nix)
    "etc/redo-on-switch/dotfiles".__assign =
      pkgs.writeText "redo-dotfiles" "the dotfiles target links into home directories; re-run it on every switch\n";
  };

  # programs the dotfiles use
  sw.__input.paths.__append = with desktop-pkgs; [
    awww        # mango's exec-once awww-daemon (wallpapers: `awww img FILE`)
  ];

  targets.dotfiles.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "dotfiles-up" ''
      #!${pkgs.runtimeShell}
      # link HOME UID:GID PROGRAM SOURCE
      link() {
        h=$1 own=$2 p=$3 src=$4
        [ -d "$h" ] || return 0      # no home (yet)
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
          [ -L "$t" ] || continue
          p=''${t##*/}
          case " $* " in *" $p "*) continue ;; esac
          case $(${bb}/readlink "$t") in
            /run/current-system/etc/dotfiles/*|${clone}/dotfiles/*) ${bb}/rm "$t" ;;
          esac
        done
        case " $* " in *" zsh "*) return 0 ;; esac
        if [ "$(${bb}/readlink "$h/.zshrc")" = .config/zsh/.zshrc ]; then
          ${bb}/rm "$h/.zshrc"
        fi
      }
      ${lib.concatStrings (lib.mapAttrsToList (user: ps: "unlink-old ${lib.escapeShellArgs ([ (home user) ] ++ ps)}\n") per-user)}
      ${lib.concatStrings (lib.concatLists (lib.mapAttrsToList (user: ps: map (link-one user) ps) per-user))}
      true
    '';
    passthru.after = [ host.targets.mounts."" ];
  };

}
