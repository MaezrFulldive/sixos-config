# My config files and colours. Leave this out and you get the same programs
# with their own defaults.
{ mixins, profiles }:

with mixins; [
  dotfiles       # the mechanism: dotfiles/<program> -> ~/.config/<program>
  personal       # the defaults that aren't files: Helix keys in zsh, nnn, the ly look
]
