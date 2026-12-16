# The configuration of all my sixos machines. It lives in /etc/sixos.
#   sixos-rebuild switch                          rebuild this machine
#   nix-build -A hosts.slave1.configuration       only build one
# `hosts-dir` is for the tests, which bring their own machine.
{ hosts-dir ? ./hosts }:

let
  sources = import ./lib/sources.nix;
  mixins = import ./lib/mixins.nix ./mixins;
  profiles = import ./lib/profiles.nix mixins ./profiles;

  site = import sources.sixos-path {
    inherit (sources) nixpkgs-path;
    yants = import sources.yants-file;

    site-dir = ./site;

    # sixos's type check is broken for this: it uses a type it doesn't define
    check-types = false;

    extra-by-name-dirs = [ ./modules ];

    # what files in site/ and hosts/ can use as arguments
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
