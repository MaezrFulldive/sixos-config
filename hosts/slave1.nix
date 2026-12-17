# ThinkPad X280, for programming and drawing.
{ mixins, profiles, ... }:

{
  settings = {
    username = "maezr";
    timezone = "America/NewYork";

    root-disk-modules = [ "nvme" ];

    # this reader needs its own driver
    fingerprint-driver = "validity";

    # temporary: remove when the reader works (it logs megabytes)
    fingerprint-debug = true;

    # makes the keys about square on this screen
    touchscreen-keyboard = {
      side-margin = 165;
      height = 240;
      font = "Iosevka 18";
    };

    menu-keepassxc-database = "/home/maezr/sync/Passwords.kdbx";

    # edit zsh's config without rebuilding
    dotfiles-live = [ "zsh" ];

    packages = pkgs: with pkgs; [
      bat
    ];
  };

  mixins = profiles.laptop ++ (with mixins; [
    dev            # Helix, Rust and C with their language servers, Claude Code
    zsh            # zsh as the login shell (its prompt and keys: profiles.personal)
    art            # Krita, GIMP, Blender, Septabee
    helium         # Chromium fork, with Widevine for DRM streams; opens links
    senpai         # IRC in the terminal
    discord
    discord-phoenix # unofficial: a patched, unfinished client
  ]) ++ profiles.personal;   # my files and my defaults, last: taste, not function
}
