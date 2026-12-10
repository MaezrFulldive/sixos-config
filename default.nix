# sixos-config: the configuration of every machine, like /etc/nixos.  It is
# cloned to /etc/sixos on each of them.
#
#   sixos-rebuild switch                                 # this machine: build it, switch to it
#   nix-build /etc/sixos -A hosts.slave1.configuration   # any machine: only build it
#
#   hosts/<name>.nix   one file per machine (the file name is its host name):
#                      its settings and the mixins it is made of
#   mixins/            the pieces machines are made of: base, boot-uefi,
#                      network, desktop, firefox ... (docs/mixins.md)
#   profiles/          lists of mixins machines share: common (every
#                      machine), server, laptop
#   modules/           services of our own, next to sixos's (docs/services.md)
#   site/              what sixos reads besides the hosts: overlay.nix,
#                      globals.nix, subnets.nix, tags.nix
#   pins.json          which sixos and nixpkgs (updated weekly, after the VM test)
#   patches/sixos/     our changes to sixos
#
# `hosts-dir` is for sixos-laptop's VM test, which builds its own test
# machine (from these mixins) instead of the ones in hosts/.
{ hosts-dir ? ./hosts }:

let
  sources = import ./lib/sources.nix;
  mixins = import ./lib/mixins.nix ./mixins;
  profiles = import ./lib/profiles.nix mixins ./profiles;

  site = import sources.sixos-path {
    inherit (sources) nixpkgs-path;
    yants = import sources.yants-file;

    # sixos reads every file in site/ (hosts.nix reads hosts/)
    site-dir = ./site;

    # The final type check refers to a `site` type that sixos's types/ does
    # not define, so it is turned off.
    check-types = false;

    # services of our own, next to sixos's by-name/
    extra-by-name-dirs = [ ./modules ];

    # extra arguments for every file in site/ and hosts/
    extra-auto-args = {
      inherit sources mixins profiles hosts-dir;
      make-host = import ./lib/make-host.nix;
    };
  };
in
{
  inherit sources site mixins profiles;
  inherit (site) hosts;
}
