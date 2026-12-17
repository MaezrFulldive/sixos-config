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

    # my soju bouncer, on the home server; it remembers the channels.
    # The password is in KeePassXC. Save it once with:
    #   secret-tool store --label='soju' service senpai
    senpai-settings = {
      address = "ircs://irc.maezr.org:6697";
      nickname = "maezr";
      password-cmd = [ "secret-tool" "lookup" "service" "senpai" ];
    };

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
