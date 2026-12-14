# Zsh as the login shell.  Function only: the shell itself, and the three
# files that make a zsh on this system behave like a shell at all.  My own
# prompt and Helix's keybindings are taste and live elsewhere --
# dotfiles/zsh/.zshrc and mixins/personal.nix
# (docs/mixins.md#function-and-taste).
#
# zsh reads nothing of bash's: no /etc/profile, no ~/.bashrc.  Its own global
# files are put in /etc here, each a link into /run/current-system (the
# zsh-etc target below), so they follow every switch:
#
#   /etc/zshenv     every zsh reads it, first of all: it sets ZDOTDIR to
#                   ~/.config/zsh, so a host with the dotfiles mixin finds
#                   dotfiles/zsh/.zshrc there.  Nothing else -- a script, or
#                   a shell inside `nix-shell`, must not have its PATH
#                   rewritten under it.
#                   (nixpkgs' zsh has its own compiled-in zshenv, in the
#                   store, whose job is to source this one.)
#   /etc/zprofile   a *login* shell reads it, and it sources /etc/profile:
#                   PATH, XDG_DATA_DIRS, the certificates, NIX_PATH, LANG.
#                   Without it a zsh login on the console would have no PATH
#                   at all.  (A desktop login gets its environment from
#                   mango-session instead, mixins/desktop/session.nix.)
#   /etc/zshrc      every *interactive* zsh reads it, before ~/.config/zsh's:
#                   completion and a history file.  Not taste -- a shell
#                   with no completion and no history is a worse shell, not
#                   a plainer one -- and a $ZDOTDIR/.zshrc overrides any of
#                   it.
#
# Root keeps busybox ash from sixos and bash from the base mixin: a broken
# ~/.config/zsh must never be able to lock you out of a root shell.
#
# Settings (hosts/<name>.nix):
#   zsh-login-shell   whether zsh is your login shell (default true).  With
#                     false it is only installed, and `zsh` starts it; your
#                     login shell stays bash.
{ lib, settings, host, pkgs, desktop-pkgs, ... }:

let
  p = desktop-pkgs;

  username = settings.username;
  login-shell = settings.zsh-login-shell or true;

  bb = "${pkgs.busybox}/bin";

  # The files a user's own zsh writes.  Never next to $ZDOTDIR/.zshrc:
  # that is a link into the generation (read-only) or, with
  # `dotfiles-live`, into the clone at /etc/sixos -- where a dump file
  # would turn up in `git status`.
  cache = "\${XDG_CACHE_HOME:-$HOME/.cache}/zsh";
  data = "\${XDG_DATA_HOME:-$HOME/.local/share}/zsh";
in
[{
  sw.__input.paths.__append = [ p.zsh ];

  extra-configuration-links = {
    "etc/zsh/zshenv".__assign = p.writeText "zshenv" ''
      # Where this machine keeps zsh's files: ~/.config/zsh, which the
      # dotfiles mixin links to dotfiles/zsh -- the copy in the generation,
      # or the clone itself where it is live.  So ~/.config/zsh/.zshrc is
      # what an interactive zsh reads after /etc/zshrc.  A host without that
      # mixin simply has no file there.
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

    # What any zsh wants, whoever's zsh it is: completion, and a history
    # that survives the terminal closing.  Both write under $HOME, never
    # next to $ZDOTDIR/.zshrc (read-only, in the store).  A user's own
    # .zshrc is read after this and can change all of it.
    # `sixos-rebuild switch` runs the zsh-etc oneshot again, so adding a
    # file here (zshrc was added after zshenv and zprofile) reaches /etc
    # without a reboot (mixins/base/sixos-rebuild.nix).
    "etc/redo-on-switch/zsh-etc".__assign =
      p.writeText "redo-zsh-etc" "the zsh-etc target makes links in /etc; re-run it on every switch\n";

    "etc/zsh/zshrc".__assign = p.writeText "zshrc" ''
      # History: shared between every open terminal, written as each command
      # finishes rather than when the shell exits, and duplicates dropped.
      HISTFILE=${data}/history
      HISTSIZE=100000
      SAVEHIST=100000
      ${bb}/mkdir -p "''${HISTFILE:h}"
      setopt share_history hist_ignore_all_dups hist_ignore_space hist_reduce_blanks

      # Completion.  compinit's dump file would land in $ZDOTDIR, which is
      # either read-only or the git clone, so it goes to the cache directory.
      ${bb}/mkdir -p "${cache}"
      autoload -Uz compinit
      compinit -d "${cache}/zcompdump"

      # Tab once to complete, again to walk the matches with the arrow keys.
      zstyle ':completion:*' menu select
      # What counts as a match: any case, and a word you are in the middle of
      # (`--colo<TAB>` -> `--color`), then the same allowing a missing
      # prefix before a `.`, `_` or `-` (`cfg<TAB>` -> `my-cfg`).
      zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=*'
      setopt complete_in_word always_to_end
      # Matches in labelled groups (files, options, parameters ...) rather
      # than one undifferentiated list, and the labels in bold.
      zstyle ':completion:*' group-name ""
      zstyle ':completion:*:descriptions' format '%B%d%b'
      zstyle ':completion:*' verbose yes
      # Completions a program ships (git, cargo, nix) are slow to work out;
      # keep them.
      zstyle ':completion:*' use-cache on
      zstyle ':completion:*' cache-path "${cache}"
    '';
  };

  # /etc/zshenv -> /run/current-system/etc/zsh/zshenv, and the same for
  # zprofile and zshrc: zsh looks for them under /etc and nowhere else (its
  # compiled-in zshenv, in the store, sources /etc/zshenv).  Like the base
  # mixin's etc-ssl, the links themselves never change -- they point into
  # /run/current-system, so what they hold follows every switch -- and a real
  # file at any of those paths is left alone.
  targets.zsh-etc.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "zsh-etc-up" ''
      #!${pkgs.runtimeShell}
      for f in zshenv zprofile zshrc; do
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
