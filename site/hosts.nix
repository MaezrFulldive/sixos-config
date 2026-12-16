# One machine per file in hosts/. A file can also be a plain sixos host (a
# function of host-final and host-prev) instead of settings and mixins.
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
