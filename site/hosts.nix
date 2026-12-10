# The machines: one file per machine in hosts/ (../hosts, or the test's own
# directory), named after it.  A host file is { settings, mixins }, made into
# a sixos host by lib/make-host.nix.  (One that is a function instead is
# taken as it is: a sixos host overlay, host-final: host-prev: ..., for a
# machine written from scratch.)
args@{ lib, hosts-dir, make-host, ... }:

lib.mapAttrs'
  (file: _:
    let
      name = lib.removeSuffix ".nix" file;
      host = import (hosts-dir + "/${file}") args;
    in
    lib.nameValuePair name (if lib.isFunction host then host else make-host args name host))
  (lib.filterAttrs (file: type: type == "regular" && lib.hasSuffix ".nix" file)
    (builtins.readDir hosts-dir))
