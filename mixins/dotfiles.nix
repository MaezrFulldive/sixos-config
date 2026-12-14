# Your own configuration files, from ../dotfiles/<program>, put in place
# on every machine: ~/.config/<program> becomes a link to
# /run/current-system/etc/dotfiles/<program>, so it changes with each
# `sixos-rebuild switch`.
#
#   dotfiles/helix        Helix (also root's, for `doas hx`)
#   dotfiles/foot         the terminal
#   dotfiles/mango        the compositor (it `source=`s /etc/mango/sixos.conf)
#   dotfiles/instantmenu  the menu's font and colours (mixins/desktop/menu)
#   dotfiles/mako         notifications
#   dotfiles/zsh          the shell's prompt and its Helix keys (mixins/zsh.nix)
#
# To change one: edit it in dotfiles/ (in /etc/sixos, or a clone), then
# `sixos-rebuild switch`; the links are read-only.  A program that writes
# its own config (KeePassXC, Syncthing) doesn't belong in here.
#
# Unless it is *live* (`dotfiles-live`), in which case ~/.config/<program>
# links to /etc/sixos/dotfiles/<program> -- the clone itself -- instead of to
# the copy in the generation.  Then an edit applies when the program next
# reads it, with no rebuild: aliases in the shell, a key in the compositor.
# git is its history; commit when it's right.  The trade is that a live file
# is outside the system: `sixos-rebuild switch --rollback` does not take it
# back, and a machine whose clone isn't at /etc/sixos falls back to the
# generation's copy.  Only your user gets live links; root always reads the
# generation, so a half-finished edit can't follow you into a root shell.
#
# A real file or directory already at ~/.config/<program> is moved aside
# to ~/.config/<program>.before-dotfiles once, not deleted.
#
# This mixin is only the mechanism, so it stays useful to someone who puts
# their own files in dotfiles/.  The files in there are mine, which makes
# them taste, so it is profiles.personal that lists this mixin -- together
# with mixins/personal.nix, which holds the defaults that aren't files
# (docs/mixins.md#function-and-taste).
#
# Settings (hosts/<name>.nix):
#   dotfiles      which programs' files each user gets; by default you get
#                 every directory in dotfiles/, root gets helix:
#                 { me = [ "helix" "foot" ]; root = [ "helix" ]; }
#   dotfiles-live  which of them you edit live, from the clone at
#                  /etc/sixos rather than from the generation (default
#                  none): [ "zsh" ]
{ lib, name, settings, host, pkgs, desktop-pkgs, ... }:

let
  dir = ../dotfiles;
  programs = builtins.attrNames
    (lib.filterAttrs (_: type: type == "directory") (builtins.readDir dir));

  per-user = settings.dotfiles or {
    ${settings.username} = programs;
    root = [ "helix" ];
  };

  # Live links come from the clone this machine is built from.  The base
  # mixin's sixos-config-owner target makes it yours at every boot, so
  # editing one needs no doas.
  clone = "/etc/sixos";
  live = settings.dotfiles-live or [ ];

  missing = lib.subtractLists programs
    (lib.unique (lib.flatten (lib.attrValues per-user ++ [ live ])));
  # (host.users is read only inside the script: it depends on the mixins,
  # this one included)
  user = u: host.users.${u} or (throw "hosts/${name}.nix: dotfiles: no user ${u}");
  home = u: (user u).home-directory or "/home/${u}";
  owner = u: "${toString (user u).uid}:${toString ((user u).gid or (user u).uid)}";

  bb = "${pkgs.busybox}/bin";

  # Where a user's ~/.config/<program> points: the clone for your live ones,
  # the generation for everything else and for every other user.
  source = user: program:
    if builtins.elem program live && user == settings.username
    then "${clone}/dotfiles/${program}"
    else "/run/current-system/etc/dotfiles/${program}";

  link-one = user: program: ''
    link ${lib.escapeShellArg (home user)} ${owner user} ${program} ${lib.escapeShellArg (source user program)}
  '';
in
assert missing == [ ] || throw "hosts/${name}.nix: dotfiles: no dotfiles/${builtins.head missing} in sixos-config";
{
  extra-configuration-links = lib.listToAttrs (map
    (program: lib.nameValuePair "etc/dotfiles/${program}" {
      __assign = builtins.path { path = dir + "/${program}"; name = "dotfiles-${program}"; };
    })
    programs) // {
    # `sixos-rebuild switch` runs the oneshot below again (mixins/base's
    # sixos-rebuild.nix): the links it makes are in home directories, not in
    # the store, and s6-rc-update leaves an already-up oneshot alone -- which
    # is how adding dotfiles/zsh put the files in the generation and left
    # ~/.config/zsh missing until the next boot.
    "etc/redo-on-switch/dotfiles".__assign =
      pkgs.writeText "redo-dotfiles" "the dotfiles target links into home directories; re-run it on every switch\n";
  };

  # what the dotfiles run
  sw.__input.paths.__append = with desktop-pkgs; [
    awww        # mango's exec-once awww-daemon (wallpapers: `awww img FILE`)
  ];

  # The links, made at boot and again by every `sixos-rebuild switch` (the
  # redo-on-switch marker above).  The script names the source of each link,
  # so adding a program to dotfiles/, or moving one to dotfiles-live, is in
  # place after that switch rather than at the next boot.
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
      ${lib.concatStrings (lib.concatLists (lib.mapAttrsToList (user: ps: map (link-one user) ps) per-user))}
      true
    '';
    passthru.after = [ host.targets.mounts."" ];
  };

}
