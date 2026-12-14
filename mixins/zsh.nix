# Zsh as the interactive shell, with Helix keybindings.
#
#   zsh                     the shell itself (nixpkgs' zsh, from the desktop
#                           pin), and your login shell: /etc/passwd says so
#   zsh-helix-mode          Helix's keys in the command line -- modes,
#                           selections, multi-cursor, registers, undo
#                           (https://github.com/Multirious/zsh-helix-mode,
#                           pinned in ../pins.json like every other source)
#   dotfiles/zsh/.zshrc     the prompt, the history, completion, and the
#                           line that sources the plugin: your own file,
#                           linked into ~/.config/zsh by the dotfiles mixin
#
# How zsh finds that file.  zsh reads nothing of bash's: no /etc/profile, no
# ~/.bashrc.  Its own two global files are put in /etc here, each a link into
# /run/current-system (the zsh-etc target below), so they follow every
# switch:
#
#   /etc/zshenv     every zsh reads it, first of all: it sets ZDOTDIR to
#                   ~/.config/zsh, which is where the dotfiles mixin puts
#                   dotfiles/zsh -- so $ZDOTDIR/.zshrc is that file.
#                   (nixpkgs' zsh has its own compiled-in zshenv, in the
#                   store, whose job is to source this one.)
#   /etc/zprofile   a *login* shell reads it, and it sources /etc/profile:
#                   PATH, XDG_DATA_DIRS, the certificates, NIX_PATH, LANG.
#                   Without it a zsh login on the console would have no PATH
#                   at all.  (A desktop login gets its environment from
#                   mango-session instead, mixins/desktop/session.nix.)
#
# Root keeps busybox ash from sixos and bash from the base mixin: a broken
# ~/.config/zsh must never be able to lock you out of a root shell.
#
# Settings (hosts/<name>.nix):
#   zsh-login-shell   whether zsh is your login shell (default true).  With
#                     false it is only installed, and `zsh` starts it; your
#                     login shell stays bash.
{ lib, settings, host, pkgs, desktop-pkgs, sources, ... }:

let
  p = desktop-pkgs;

  username = settings.username;
  login-shell = settings.zsh-login-shell or true;

  # The plugin, built by its own default.nix (it installs the two .zsh files
  # into share/zsh-helix-mode).  It goes into `sw`, so the path the zshrc
  # sources is /run/current-system/sw/share/zsh-helix-mode/... on every
  # machine, and follows each switch instead of naming a store path.
  zsh-helix-mode = p.callPackage sources.zsh-helix-mode { };

  bb = "${pkgs.busybox}/bin";
in
[{
  sw.__input.paths.__append = [ p.zsh zsh-helix-mode ];

  extra-configuration-links = {
    # Read by every zsh, interactive or not, so it only says where the rest
    # is -- nothing that a script, or a shell inside `nix-shell`, would mind
    # having changed under it (PATH belongs in zprofile, below).
    "etc/zsh/zshenv".__assign = p.writeText "zshenv" ''
      # Where this machine keeps zsh's files: ~/.config/zsh, which is a link
      # to dotfiles/zsh in the configuration (mixins/dotfiles.nix).  So
      # ~/.config/zsh/.zshrc is what an interactive zsh reads.
      : ''${ZDOTDIR:=$HOME/.config/zsh}
      export ZDOTDIR
    '';

    # The login shell's environment, which for bash is /etc/profile.  zsh
    # doesn't read that file, so read it here, in sh emulation -- then there
    # is one list of variables for both shells (mixins/base/default.nix)
    # rather than two that drift apart.
    "etc/zsh/zprofile".__assign = p.writeText "zprofile" ''
      [ -r /etc/profile ] && emulate sh -c 'source /etc/profile'
    '';
  };

  # /etc/zshenv -> /run/current-system/etc/zsh/zshenv, and the same for
  # zprofile: zsh looks for both under /etc and nowhere else (its compiled-in
  # one, in the store, sources /etc/zshenv).  Like the base mixin's etc-ssl,
  # the links themselves never change -- they point into /run/current-system,
  # so what they hold follows every switch -- and a real file at either path
  # is left alone.
  targets.zsh-etc.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "zsh-etc-up" ''
      #!${pkgs.runtimeShell}
      for f in zshenv zprofile; do
        want=/run/current-system/etc/zsh/$f
        if [ -L /etc/$f ]; then
          [ "$(${bb}/readlink /etc/$f)" = "$want" ] ||
            ${bb}/ln -sfn "$want" /etc/$f || true
        elif [ ! -e /etc/$f ]; then
          ${bb}/ln -s "$want" /etc/$f || true
        fi
      done
      true
    '';
    passthru.after = [ host.targets.mounts."" ];
  };

}

# Your login shell, the one /etc/passwd names.  The base mixin set it to
# bash and this mixin comes after it, so this replaces it; with
# `zsh-login-shell = false` nothing is written here and base's bash stands.
(lib.optionalAttrs login-shell {
  users.${username}.shell.__assign = "${p.zsh}/bin/zsh";
})
]
