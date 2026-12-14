# My zsh: the prompt and Helix's keys.  Taste only -- the shell itself, its
# completion and its history are mixins/zsh.nix, in /etc/zshrc, which zsh
# reads before this file (docs/mixins.md#function-and-taste).
#
# ZDOTDIR is ~/.config/zsh, so this is the file zsh reads.  It is live
# (`dotfiles-live` in hosts/slave1.nix): that link points at
# /etc/sixos/dotfiles/zsh, the clone itself, so an edit here is in the next
# shell -- no rebuild -- and `source ~/.config/zsh/.zshrc` puts it in this
# one.  Commit when it's right; a rollback won't take it back.  Only
# interactive shells read it; a script that runs `zsh` gets none of it.

# The prompt: ⌠~⌡ †, the dagger magenta when the last command worked and red
# when it didn't (%(?.magenta.red)).
PROMPT='%F{cyan}⌠%F{white}%1~%F{cyan}⌡%F{%(?.magenta.red)} †%F{cyan} %f'

# A directory name on its own means `cd` into it (autocd), zsh's extra glob
# operators (`^x`, `x~y`, `(#i)`), and no terminal bell.
setopt autocd extended_glob no_beep

# Aliases and functions, whatever they are this week.
# alias ll='ls -l'
# alias gs='git status --short'
# alias sw='sixos-rebuild switch'

# Helix's keys in the command line: modes, selections, multi-cursor,
# registers, undo with its selection history, Alt+Enter for multi-line.
# zsh-helix-mode comes with mixins/personal.nix, so the path is the same on
# every machine of mine and follows each switch rather than naming a store
# path; the test is what a machine without that mixin falls through.
# Sourced last: it binds the keys.
#
# The clipboard keys (" register) use wl-copy and wl-paste, which the desktop
# mixin installs.  To change the cursor colours per mode, set
# ZHM_CURSOR_NORMAL / ZHM_CURSOR_SELECT / ZHM_CURSOR_INSERT before this.
zhm=/run/current-system/sw/share/zsh-helix-mode/zsh-helix-mode.plugin.zsh
[[ -r $zhm ]] && source $zhm
unset zhm
