# Alexander's defaults: the taste, not the function.
#
# Everything in this mixin (and in profiles.personal, which carries it) is
# here because *I* like it, not because the machine needs it.  Leave the
# whole profile out and you get the same system with the same programs --
# it still builds, boots, logs in, draws and plays sound -- but with every
# program's own defaults instead of mine.  That is the only thing this
# separation is for: someone who wants these programs shouldn't have to take
# my keybindings with them (docs/mixins.md#function-and-taste).
#
# What's in here:
#   zsh-helix-mode   Helix's keys in the zsh command line, which
#                    dotfiles/zsh/.zshrc sources.  Only on a host that has
#                    the zsh mixin -- the shell itself is function, these
#                    keys are not
#                    (https://github.com/Multirious/zsh-helix-mode, pinned
#                    in ../pins.json)
#   the shell's      zsh-autosuggestions (the greyed-out rest of the line,
#   look as you      from your history, accepted with a right arrow) and
#   type             zsh-syntax-highlighting (a command red until it is one
#                    that exists).  Both have to be wired into
#                    zsh-helix-mode, which dotfiles/zsh/.zshrc does; the
#                    plain completion everything else relies on is the zsh
#                    mixin's /etc/zshrc, not these
#   the ly look      the login screen's animation, big clock, box title and
#                    vi_mode.  A host's own `ly-settings` still wins; the
#                    mixin that *makes* ly work is desktop
#
# The configuration files themselves (helix, foot, mango, mako, instantmenu,
# zsh) are taste too, and they come with the dotfiles mixin, which is next
# to this one in profiles.personal.  That one is only the mechanism -- it
# links ../dotfiles/<program> into ~/.config -- so it stays usable by
# someone who replaces the files with their own.
#
# After `desktop` (the ly look overrides its settings) and, for the plugin
# to be of any use, listed alongside `zsh`.  Putting profiles.personal last
# in a host's list satisfies both.
{ lib, desktop-pkgs, sources, has-mixin, ... }:

let
  p = desktop-pkgs;

  # Built by its own default.nix, which installs the plugin into
  # share/zsh-helix-mode.  It goes into `sw`, so dotfiles/zsh/.zshrc can
  # source /run/current-system/sw/share/zsh-helix-mode/... -- a path that is
  # the same on every machine and follows each switch, rather than a store
  # path baked into a dotfile.
  zsh-helix-mode = p.callPackage sources.zsh-helix-mode { };
in
[

# Helix's keys at the prompt, on a host whose shell is zsh.  Without the zsh
# mixin the plugin would be a share/ directory nothing can read, and
# dotfiles/zsh/.zshrc (which tests for it) would skip it anyway.
(lib.optionalAttrs (has-mixin "zsh") {
  sw.__input.paths.__append = [
    zsh-helix-mode
    p.zsh-autosuggestions        # share/zsh/plugins/zsh-autosuggestions/
    p.zsh-syntax-highlighting    # share/zsh-syntax-highlighting/
  ];
})

# The ly look.  It only fills in: anything in the host's own `ly-settings`
# wins (`// s`), and so does whatever another mixin has already asked for --
# fingerprint's `allow_empty_password`, for instance.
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
