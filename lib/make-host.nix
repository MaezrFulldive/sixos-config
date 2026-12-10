# Turns a host file (hosts/<name>.nix) into what sixos wants for a host: an
# overlay on it (host-final: host-prev: ...).
#
# A host file evaluates to
#
#   {
#     settings = { username = "me"; ... };     # read by the mixins
#     mixins = with mixins; [ base boot-uefi network ... ];
#   }
#
# The mixins are applied in that order, so a later one can change what an
# earlier one set (there are no priorities like NixOS's mkForce).  Lists
# inside the list are flattened, so a list of mixins can be shared.
#
# A mixin is a function, called with one attrset, like a NixOS module:
#
#   lib, infuse, sources ...   the arguments sixos gives every site file
#   name                       the host's name ("slave1")
#   settings                   the host's settings, with the defaults below
#   host                       the finished host (sixos's host-final):
#                              host.pkgs, host.services, host.targets ...
#   pkgs                       host.pkgs: the base system's nixpkgs (s6,
#                              busybox, doas, nix), as pinned by sixos
#   desktop-pkgs               a current NixOS release: the kernel, the
#                              desktop and nearly every program
#   has-mixin                  has-mixin "firefox": does this host use it?
#
# and returns an infusion, or a list of them (docs/mixins.md).  Inline
# mixins in a host file work the same way:
#
#   ({ host, ... }: { targets.earlyoom.__assign = host.services.earlyoom { }; })
#
# A plain attrset in the list is applied as an infusion as it is.
site-args@{ lib, infuse, sources, ... }:
name:
host-file:

let
  unknown = lib.attrNames (builtins.removeAttrs host-file [ "settings" "mixins" ]);

  # settings that several mixins read; the rest are read with `or` by the
  # one mixin that uses them (and listed at its top)
  defaults = {
    uid = 1000;
    packages = pkgs: [ ];       # more programs: `packages = pkgs: [ pkgs.helix ];`
    session-commands = [ ];     # programs that run while you're logged in (desktop)
  };
  settings = defaults // (host-file.settings or { });

  mixins = lib.flatten (host-file.mixins or [ ]);
  names = map (m: m.mixin-name) (builtins.filter (m: builtins.isAttrs m && m ? mixin-name) mixins);

  apply = host-final: m:
    let
      args = site-args // {
        inherit name settings;
        host = host-final;
        pkgs = host-final.pkgs;
        desktop-pkgs = sources.desktop-pkgs;
        has-mixin = n: builtins.elem n names;
      };
    in
    if builtins.isAttrs m && m ? mixin-name then lib.toList (m.mixin args)
    else if builtins.isFunction m then lib.toList (m args)
    else if builtins.isAttrs m then [ m ]
    else throw "hosts/${name}.nix: mixins: ${builtins.typeOf m} is not a mixin (a function or an attrset)";
in
assert unknown == [ ] || throw "hosts/${name}.nix: unknown attribute(s) ${toString unknown}; a host file has `settings` and `mixins`";
assert host-file ? mixins || throw "hosts/${name}.nix: no `mixins = [ ... ];`";

host-final: host-prev:
infuse host-prev (lib.concatMap (apply host-final) mixins)
