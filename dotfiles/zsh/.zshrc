# Zsh, as the interactive shell: Helix keybindings and the prompt.
#
# ZDOTDIR is ~/.config/zsh, a link to this directory in the store, so this
# is the file zsh reads (mixins/zsh.nix sets ZDOTDIR in /etc/zshenv).  It is
# read-only, like every dotfile here: edit it in /etc/sixos/dotfiles/zsh and
# `sixos-rebuild switch`.  Nothing in here may write next to itself -- the
# history and the completion cache are sent to the home directory below.
#
# Only interactive shells read this file; a script that runs `zsh` gets none
# of it.

# The prompt: ⌠~⌡ †, the dagger magenta when the last command worked and red
# when it didn't (%(?.magenta.red)).
PROMPT='%F{cyan}⌠%F{white}%1~%F{cyan}⌡%F{%(?.magenta.red)} †%F{cyan} %f'

# History, in the home directory (this one is read-only).  Shared between
# every open terminal, written as each command finishes rather than when the
# shell exits, and duplicates dropped.
HISTFILE=${XDG_DATA_HOME:-$HOME/.local/share}/zsh/history
HISTSIZE=100000
SAVEHIST=100000
mkdir -p "${HISTFILE:h}"
setopt share_history hist_ignore_all_dups hist_ignore_space hist_reduce_blanks

# Odds and ends: a directory name on its own means `cd` into it (autocd),
# zsh's extra glob operators (`^x`, `x~y`, `(#i)`), and no terminal bell.
setopt autocd extended_glob no_beep

# Completion.  compinit's dump file would land next to this file, which is
# read-only, so it goes to the cache directory instead.
autoload -Uz compinit
mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}/zsh"
compinit -d "${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompdump"
zstyle ':completion:*' menu select                      # arrow keys through the matches
zstyle ':completion:*' matcher-list 'm:{a-z}={A-Za-z}'  # case-insensitive
zstyle ':completion:*' use-cache on
zstyle ':completion:*' cache-path "${XDG_CACHE_HOME:-$HOME/.cache}/zsh"

# Helix keybindings (zsh-helix-mode, from mixins/zsh.nix).  It comes with
# the system's programs, so the path is the same on every machine that has
# the zsh mixin and follows each switch.  Sourced last: it binds the keys.
#
# The clipboard keys (" register) use wl-copy and wl-paste, which the
# desktop mixin installs.  To change the cursor colours per mode, set
# ZHM_CURSOR_NORMAL / ZHM_CURSOR_SELECT / ZHM_CURSOR_INSERT before this.
zhm=/run/current-system/sw/share/zsh-helix-mode/zsh-helix-mode.plugin.zsh
[[ -r $zhm ]] && source $zhm
unset zhm
