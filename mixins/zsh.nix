# zsh as your login shell, with completion and history. zsh doesn't read
# bash's files, so it gets its own three in /etc: zshenv (where your config
# is), zprofile (reads /etc/profile) and zshrc. Root keeps bash, so a broken
# zsh config can't lock you out.
# Setting: zsh-login-shell (default true)
{ lib, settings, host, pkgs, desktop-pkgs, ... }:

let
  p = desktop-pkgs;

  username = settings.username;
  login-shell = settings.zsh-login-shell or true;

  bb = "${pkgs.busybox}/bin";

  # not next to .zshrc, which is read-only or in the git clone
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

    # run zsh-etc again after a switch (base/sixos-rebuild.nix)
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

(lib.optionalAttrs login-shell {
  users.${username}.shell.__assign = "${p.zsh}/bin/zsh";
})
]
