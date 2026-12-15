# slave1: the ThinkPad X280, for programming and for drawing on the go.  The
# file name ("slave1") is the host name; `sixos-rebuild switch` on the
# machine builds this file (docs/configuring.md).
{ mixins, profiles, ... }:

{
  settings = {
    username = "maezr";
    timezone = "America/Phoenix";

    # kernel modules the initrd needs to find the root disk
    root-disk-modules = [ "nvme" ];

    # The X280's reader (06cb:009a) is the one stock libfprint doesn't know,
    # so this host -- and only this host -- builds the validity driver.
    # (The fingerprint mixin itself comes with profiles.laptop; falcon's
    # reader is supported as it is and leaves this at "stock".)
    fingerprint-driver = "validity";

    # TEMPORARY, while working out why verifying fails: the driver logs
    # every step to /var/log/fprintd/current.  Take this line out again
    # afterwards -- it writes megabytes per attempt.
    fingerprint-debug = true;

    # The on-screen keyboard, sized for this panel.  The screen is 1097
    # logical pixels wide (1920 at the 1.75 scale mango gives it).  165
    # either side leaves 767 for the keyboard, and its landscape layer is 13
    # keys wide, so a key comes out 59 wide; 240 of height over 4 rows makes
    # them 60 tall, near enough square.  Full width would be 84 by 75, the
    # wide flat keys.
    touchscreen-keyboard = {
      side-margin = 165;
      height = 240;
      font = "Iosevka 18";
    };

    # The menu (Super+A; mixins/desktop/menu) takes this host as it is: a
    # laptop, so the power profiles are in it (Super+B), and the screen
    # locks after ten minutes.  To change either:
    # menu-idle = { lock = 20; screen-off = 0; };   # 0: never
    # menu-laptop = false;                          # a machine with no battery
    #
    # Which database Super+K reads -- and, since KeePassXC is also this
    # machine's keyring, the one programs store their own passwords in
    # (mixins/desktop/session.nix).  ~/sync is a Syncthing folder, so the
    # same database is on every machine; KeeShare's shared groups are files
    # in ~/sync/keeshare next to it (docs/configuring.md).
    menu-keepassxc-database = "/home/maezr/sync/Passwords.kdbx";

    # My zsh config is live: ~/.config/zsh links to the clone at
    # /etc/sixos/dotfiles/zsh, not to the copy in the generation, so an
    # alias added to .zshrc is there in the next shell -- no rebuild.  git
    # is its history (commit when it's right); a rollback does not take it
    # back.  Add more of dotfiles/ as you want them live:
    # dotfiles-live = [ "zsh" "helix" ];
    dotfiles-live = [ "zsh" ];

    # More programs, from nixpkgs (search on https://search.nixos.org/packages).
    # (Helix and Claude Code come with the dev mixin; programs that aren't
    # free software must be listed in lib/sources.nix.)
    packages = pkgs: with pkgs; [
      bat
      # thunderbird
    ];
    # (nnn is the file manager and the file picker now, from the desktop
    # mixin -- mixins/desktop/session.nix, docs/configuring.md#the-portals-and-the-file-picker)

    # Septabee is the "linux-offline" build, which needs no network of its
    # own.  The smaller one, which downloads the rest on first run:
    # septabee-variant = "linux";
    # A newer Septabee build than mixins/art/septabee.nix's:
    # septabee-archive = { name = "septabee_linux_B_T34.7z"; sha256 = "..."; };

    # Programs that run while you're logged in (docs/services.md).  (mako
    # needs no entry: the first notification starts it.)
    # session-commands = [ "waybar" ];

    # Extra ly settings, over the dotfiles mixin's look, see
    # https://codeberg.org/fairyglade/ly (res/config.ini):
    # ly-settings = { animation = "matrix"; bigclock = "en"; };
  };

  # What the machine is made of, in this order (docs/mixins.md).  The desktop,
  # the touchscreen and the fingerprint reader are all in profiles.laptop.
  mixins = profiles.laptop ++ (with mixins; [
    dev            # Helix, Rust and C with their language servers, Claude Code
    zsh            # zsh as the login shell (its prompt and keys: profiles.personal)
    art            # Krita, GIMP, Blender, Septabee
    helium         # Chromium fork, with Widevine for DRM streams; opens links
    discord
    discord-phoenix # Discord's native client (patched), next to that one

    # Anything else, as an inline mixin, e.g. a service:
    # ({ host, ... }: {
    #   targets.earlyoom.__assign = host.services.earlyoom { };
    # })
  ]) ++ profiles.personal;   # my files and my defaults, last: taste, not function
}
