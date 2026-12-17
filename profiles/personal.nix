# My config files and colours. Leave this out and you get the same programs
# with their own defaults.
{ mixins, profiles }:

with mixins; [
  dotfiles       # links config files; the modes are explained in mixins/dotfiles.nix
  (dotfile "foot" "live")
  (dotfile "helix" "live")
  (dotfile "instantmenu" "live")
  (dotfile "mako" "live")
  (dotfile "mango" "live")
  (dotfile "zsh" "live")
  personal       # the defaults that aren't files: Helix keys in zsh, nnn, the ly look
]
