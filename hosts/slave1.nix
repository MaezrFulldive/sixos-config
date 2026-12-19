# ThinkPad X280, for programming and drawing.
{ mixins, profiles, ... }:

{
  settings = {
    username = "maezr";
    timezone = "America/New_York";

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

    packages = pkgs: with pkgs; [
      bat
      senpai   # IRC in the terminal
    ];
  };

  mixins = profiles.laptop ++ (with mixins; [
    dev            # Helix, Rust and C with their language servers, Claude Code
    zsh            # zsh as the login shell (its prompt and keys: profiles.personal)
    art            # Krita, GIMP, Blender, Septabee
    (package "helium")            # Chromium fork, with Widevine for DRM streams; opens links
    (dotfile "senpai" "locked")
    (package "discord")
    (package "discord-phoenix")   # unofficial: a patched, unfinished client
  ]) ++ profiles.personal;   # my files and my defaults, last: taste, not function
}
