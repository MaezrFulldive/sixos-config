# Alexander's taste, as opposed to what makes a machine work: my
# configuration files and my defaults.  Every host of mine ends with this,
# after the function (docs/mixins.md#function-and-taste).
#
# Leave it out and the machine is the same machine -- same programs, same
# services, same keys from sixos and mango -- with each program's own
# defaults instead of mine.  That is the whole point: someone who wants
# these programs can clone this repository, drop one name from their host
# file, and get none of my rice.
{ mixins, profiles }:

with mixins; [
  dotfiles       # the mechanism: dotfiles/<program> -> ~/.config/<program>
  personal       # the defaults that aren't files: Helix keys in zsh, the ly look
]
