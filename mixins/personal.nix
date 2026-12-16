# My taste, in the parts that aren't config files: Helix keys, suggestions and
# colours in zsh, and how the login screen looks. Nothing here is needed to
# make a machine work.
{ lib, desktop-pkgs, sources, has-mixin, ... }:

let
  p = desktop-pkgs;

  zsh-helix-mode = p.callPackage sources.zsh-helix-mode { };
in
[

(lib.optionalAttrs (has-mixin "zsh") {
  sw.__input.paths.__append = [
    zsh-helix-mode
    p.zsh-autosuggestions        # share/zsh/plugins/zsh-autosuggestions/
    p.zsh-syntax-highlighting    # share/zsh-syntax-highlighting/
  ];
})

# a host's own `ly-settings` win over these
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
