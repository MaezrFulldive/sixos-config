# Links dotfiles/<program> to ~/.config/<program>. To use your own files,
# replace the ones in dotfiles/.
# Normally a change there needs `sixos-rebuild switch`. Programs listed in
# `dotfiles-live` link straight to /etc/sixos instead, so edits apply at once,
# but rolling back the system doesn't undo them. If you already have files in
# ~/.config/<program>, they're moved to <program>.before-dotfiles.
# zsh's .zshrc is also linked to ~/.zshrc, where you'd look for it.
# Settings:
#   dotfiles       who gets what: { me = [ "helix" "foot" ]; root = [ "helix" ]; }
#                  (default: everything for you, helix for root)
#   dotfiles-live  for example [ "zsh" ]
{ lib, name, settings, host, pkgs, desktop-pkgs, ... }:

let
  dir = ../dotfiles;
  programs = builtins.attrNames
    (lib.filterAttrs (_: type: type == "directory") (builtins.readDir dir));

  per-user = settings.dotfiles or {
    ${settings.username} = programs;
    root = [ "helix" ];
  };

  clone = "/etc/sixos";
  live = settings.dotfiles-live or [ ];

  missing = lib.subtractLists programs
    (lib.unique (lib.flatten (lib.attrValues per-user ++ [ live ])));
  user = u: host.users.${u} or (throw "hosts/${name}.nix: dotfiles: no user ${u}");
  home = u: (user u).home-directory or "/home/${u}";
  owner = u: "${toString (user u).uid}:${toString ((user u).gid or (user u).uid)}";

  bb = "${pkgs.busybox}/bin";

  source = user: program:
    if builtins.elem program live && user == settings.username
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
    programs) // {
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
      # unlink-old HOME: links to programs that are no longer in dotfiles/
      unlink-old() {
        for t in "$1"/.config/*; do
          [ -L "$t" ] && [ ! -e "$t" ] || continue
          case $(${bb}/readlink "$t") in
            /run/current-system/etc/dotfiles/*) ${bb}/rm "$t" ;;
          esac
        done
      }
      ${lib.concatMapStrings (user: "unlink-old ${lib.escapeShellArg (home user)}\n") (lib.attrNames per-user)}
      ${lib.concatStrings (lib.concatLists (lib.mapAttrsToList (user: ps: map (link-one user) ps) per-user))}
      true
    '';
    passthru.after = [ host.targets.mounts."" ];
  };

}
