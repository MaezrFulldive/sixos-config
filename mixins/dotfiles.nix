# Your own configuration files, from ../dotfiles/<program>, put in place
# on every machine: ~/.config/<program> becomes a link to
# /run/current-system/etc/dotfiles/<program>, so it changes with each
# `sixos-rebuild switch`.  Also your look of the ly login screen.
#
#   dotfiles/helix        Helix (also root's, for `doas hx`)
#   dotfiles/foot         the terminal
#   dotfiles/mango        the compositor (it `source=`s /etc/mango/sixos.conf)
#   dotfiles/instantmenu  the menu's font and colours (mixins/desktop/menu)
#   dotfiles/mako         notifications
#
# To change one: edit it in dotfiles/ (in /etc/sixos, or a clone), then
# `sixos-rebuild switch`; the links are read-only.  A program that writes
# its own config (KeePassXC, Syncthing) doesn't belong in here.
#
# A real file or directory already at ~/.config/<program> is moved aside
# to ~/.config/<program>.before-dotfiles once, not deleted.
#
# Settings (hosts/<name>.nix):
#   dotfiles      which programs' files each user gets; by default you get
#                 every directory in dotfiles/, root gets helix:
#                 { me = [ "helix" "foot" ]; root = [ "helix" ]; }
#   ly-settings   still wins over the ly look below
{ lib, name, settings, host, pkgs, desktop-pkgs, has-mixin, ... }:

let
  dir = ../dotfiles;
  programs = builtins.attrNames
    (lib.filterAttrs (_: type: type == "directory") (builtins.readDir dir));

  per-user = settings.dotfiles or {
    ${settings.username} = programs;
    root = [ "helix" ];
  };

  missing = lib.subtractLists programs (lib.unique (lib.flatten (lib.attrValues per-user)));
  # (host.users is read only inside the script: it depends on the mixins,
  # this one included)
  user = u: host.users.${u} or (throw "hosts/${name}.nix: dotfiles: no user ${u}");
  home = u: (user u).home-directory or "/home/${u}";
  owner = u: "${toString (user u).uid}:${toString ((user u).gid or (user u).uid)}";

  bb = "${pkgs.busybox}/bin";
  link-one = user: program: ''
    link ${lib.escapeShellArg (home user)} ${owner user} ${program}
  '';
in
assert missing == [ ] || throw "hosts/${name}.nix: dotfiles: no dotfiles/${builtins.head missing} in sixos-config";
[{
  extra-configuration-links = lib.listToAttrs (map
    (program: lib.nameValuePair "etc/dotfiles/${program}" {
      __assign = builtins.path { path = dir + "/${program}"; name = "dotfiles-${program}"; };
    })
    programs);

  # what the dotfiles run
  sw.__input.paths.__append = with desktop-pkgs; [
    awww        # mango's exec-once awww-daemon (wallpapers: `awww img FILE`)
  ];

  # The links, made at boot and whenever this changes
  targets.dotfiles.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "dotfiles-up" ''
      #!${pkgs.runtimeShell}
      # link HOME UID:GID PROGRAM
      link() {
        h=$1 own=$2 p=$3
        [ -d "$h" ] || return 0      # no home (yet)
        if [ ! -d "$h/.config" ]; then
          ${bb}/mkdir -p "$h/.config" && ${bb}/chown "$own" "$h/.config"
        fi
        t="$h/.config/$p"
        if [ -e "$t" ] && [ ! -L "$t" ]; then
          ${bb}/mv "$t" "$t.before-dotfiles" || return 0
          echo "moved $t aside to $t.before-dotfiles"
        fi
        ${bb}/ln -sfn "/run/current-system/etc/dotfiles/$p" "$t"
        ${bb}/chown -h "$own" "$t"
      }
      ${lib.concatStrings (lib.concatLists (lib.mapAttrsToList (user: ps: map (link-one user) ps) per-user))}
      true
    '';
    passthru.after = [ host.targets.mounts."" ];
  };

}

# The ly look (a host's own ly-settings win over it)
(lib.optionalAttrs (has-mixin "desktop") {
  targets.ly.__input.settings = s: {
    animation = "colormix";
    bigclock = "fa";
    blank_box = false;
    box_title = "WELCOME ALEXANDER";
    vi_mode = true;
    doom_top_color = "0x00FF0000";
    doom_middle_color = "0x00FFFF00";
  } // s;
})
]
