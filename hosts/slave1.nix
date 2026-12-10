# The laptop.  The file name ("laptop") is the host name; `sixos-rebuild
# switch` on the machine builds this file (docs/configuring.md).
{ mixins, ... }:

{
  settings = {
    username = "maezr";

    # kernel modules the initrd needs to find the root disk
    root-disk-modules = [ "nvme" ];

    # nixpkgs.config.allowUnfree = true;

    # More programs, from nixpkgs (search on https://search.nixos.org/packages):
    packages = pkgs: with pkgs; [ 
        helix 
	bat
	yazi
	#claude-code 
        #thunderbird
    ];

    # Programs that run while you're logged in (docs/services.md):
    session-commands = [ "mako" ];

    # Extra ly settings, see https://codeberg.org/fairyglade/ly (res/config.ini):
    ly-settings = { animation = "matrix"; bigclock = "en"; };
  };

  # What the machine is made of, in this order (docs/mixins.md)
  mixins = with mixins; [
    base           # users, doas, /etc, the clock, the nix-daemon, sixos-rebuild
    boot-uefi      # GRUB, the kernel and firmware, the root disk
    network        # NetworkManager (nmtui)
    rescue-tools   # git, curl, ssh, w3m, disk tools ...
    desktop        # ly + mango, sound, screenshots, clipboard, portals
    firefox        # with DRM for streaming
    qutebrowser    # with mpv + yt-dlp, GStreamer, spell checking and pdf.js

    # sshd         # to push updates from another computer

    # Anything else, as an inline mixin, e.g. a service:
    # ({ host, ... }: {
    #   targets.earlyoom.__assign = host.services.earlyoom { };
    # })
  ];
}
