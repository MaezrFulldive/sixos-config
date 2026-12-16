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

# `n` is nnn, and leaves the shell in the folder you quit it in.
# (`nnn` itself can't: a program can't move the shell that started it.)
[[ -r /run/current-system/sw/share/quitcd/quitcd.bash_sh_zsh ]] &&
  source /run/current-system/sw/share/quitcd/quitcd.bash_sh_zsh

# Everything below is a plugin from mixins/personal.nix, in `sw`, so the
# paths are the same on every machine of mine and follow each switch instead
# of naming a store path.  Each `[[ -r ]]` test is what a machine without
# that mixin falls through.  The order matters and is the one the three
# plugins' own documentation asks for: Helix keys, then suggestions, then
# highlighting last of all.
plugins=/run/current-system/sw/share

# Helix's keys in the command line: modes, selections, multi-cursor,
# registers, undo with its selection history, Alt+Enter for multi-line.
# Sourced before the other two: they wrap its widgets.
#
# The clipboard keys (" register) use wl-copy and wl-paste, which the desktop
# mixin installs.  To change the cursor colours per mode, set
# ZHM_CURSOR_NORMAL / ZHM_CURSOR_SELECT / ZHM_CURSOR_INSERT before this.
zhm=$plugins/zsh-helix-mode/zsh-helix-mode.plugin.zsh
[[ -r $zhm ]] && source $zhm

# The rest of the line, greyed out, from the history: right arrow (or `l` in
# normal mode) takes it, and typing on past it ignores it.  It knows nothing
# of Helix's keys on its own, so it is told which of them move the cursor and
# which replace the line -- the widget lists are zsh-helix-mode's own
# compatibility note.  They are read at the first prompt, which is why they
# can be set after sourcing it.
autosuggest=$plugins/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh
if [[ -r $autosuggest ]]; then
  source $autosuggest
  ZSH_AUTOSUGGEST_CLEAR_WIDGETS+=(
    zhm_history_prev zhm_history_next
    zhm_prompt_accept zhm_accept zhm_accept_or_insert_newline
  )
  ZSH_AUTOSUGGEST_ACCEPT_WIDGETS+=(zhm_move_right zhm_clear_selection_move_right)
  # Word-at-a-time accepting (`w`/`e`) is left out on purpose: it stops one
  # character short, which upstream knows about and finds as annoying as I
  # do.  Uncomment to have it anyway.
  # ZSH_AUTOSUGGEST_PARTIAL_ACCEPT_WIDGETS+=(zhm_move_next_word_start zhm_move_next_word_end)
fi

# A command is red until it is one that exists, quoting that is not closed
# stays obvious, and a path that is there is underlined.  It has to come
# after zsh-helix-mode and then hand the selection highlight back to it,
# which is what the hook does -- without it, typing over a selection shows
# no selection.
highlight=$plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
if [[ -r $highlight ]]; then
  source $highlight
  (( $+functions[zhm-add-update-region-highlight-hook] )) \
    && zhm-add-update-region-highlight-hook
fi

unset zhm autosuggest highlight plugins
