# slave1: the ThinkPad X280, for programming.  The file name ("slave1") is
# the host name; `sixos-rebuild switch` on the machine builds this file
# (docs/configuring.md).
{ mixins, profiles, ... }:

{
  settings = {
    username = "maezr";

    # kernel modules the initrd needs to find the root disk
    root-disk-modules = [ "nvme" ];

    # the X280's reader (06cb:009a) needs the validity driver
    fingerprint-driver = "validity";

    # TEMPORARY, while working out why verifying fails: the driver logs
    # every step to /var/log/fprintd/current.  Take this line out again
    # afterwards -- it writes megabytes per attempt.
    fingerprint-debug = true;

    # More programs, from nixpkgs (search on https://search.nixos.org/packages).
    # (Helix and Claude Code come with the dev mixin; programs that aren't
    # free software must be listed in lib/sources.nix.)
    packages = pkgs: with pkgs; [
      bat
      yazi
      # thunderbird
    ];

    # Programs that run while you're logged in (docs/services.md).  (mako
    # needs no entry: the first notification starts it.)
    # session-commands = [ "waybar" ];

    # Extra ly settings, over the dotfiles mixin's look, see
    # https://codeberg.org/fairyglade/ly (res/config.ini):
    # ly-settings = { animation = "matrix"; bigclock = "en"; };
  };

  # What the machine is made of, in this order (docs/mixins.md)
  mixins = profiles.laptop ++ (with mixins; [
    dev            # Helix, Rust and C with their language servers, Claude Code
    fingerprint    # log in at ly with a finger (fprintd-enroll first)

    # Anything else, as an inline mixin, e.g. a service:
    # ({ host, ... }: {
    #   targets.earlyoom.__assign = host.services.earlyoom { };
    # })
  ]);
}
