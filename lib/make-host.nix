# Turns a host file into a sixos host, by applying its mixins in order. Later
# ones win. docs/configuring.md explains host files and what a mixin gets as
# arguments.
site-args@{ lib, infuse, sources, ... }:
name:
host-file:

let
  unknown = lib.attrNames (builtins.removeAttrs host-file [ "settings" "mixins" ]);

  # settings that several mixins read
  defaults = {
    uid = 1000;
    packages = pkgs: [ ];       # more programs: `packages = pkgs: [ pkgs.helix ];`
    session-commands = [ ];     # programs that run while you're logged in (desktop)
  };
  settings = defaults // (host-file.settings or { });

  mixins = lib.flatten (host-file.mixins or [ ]);
  names = map (m: m.mixin-name) (builtins.filter (m: builtins.isAttrs m && m ? mixin-name) mixins);

  # what each `(dotfile PROGRAM MODE)` says; the last one for a program wins
  dotfile-modes = lib.foldl' (all: m: all // (if builtins.isAttrs m then m.dotfile-modes or { } else { })) { } mixins;

  # what `(package NAME)` and the `packages` setting install, by name
  package-names = map (m: m.package-name) (builtins.filter (m: builtins.isAttrs m && m ? package-name) mixins)
    ++ map lib.getName (settings.packages sources.desktop-pkgs);

  # mixins/personal/variables.nix, if the host has that mixin
  personal = lib.optionalAttrs (builtins.elem "personal" names) (import ../mixins/personal/variables.nix)
    // (settings.personal or { });

  apply = host-final: session-env: m:
    let
      args = site-args // {
        inherit name settings dotfile-modes personal session-env;
        host = host-final;
        pkgs = host-final.pkgs;
        desktop-pkgs = sources.desktop-pkgs;
        has-mixin = n: builtins.elem n names;
        has-package = n: builtins.elem n package-names;
      };
    in
    if builtins.isAttrs m && m ? mixin-name then lib.toList (m.mixin args)
    else if builtins.isFunction m then lib.toList (m args)
    else if builtins.isAttrs m then [ m ]
    else throw "hosts/${name}.nix: mixins: ${builtins.typeOf m} is not a mixin (a function or an attrset)";
in
assert unknown == [ ] || throw "hosts/${name}.nix: unknown attribute(s) ${toString unknown}; a host file has `settings` and `mixins`";
assert dotfile-modes == { } || builtins.elem "dotfiles" names
  || throw "hosts/${name}.nix: (dotfile ...) needs the `dotfiles` mixin too";
assert host-file ? mixins || throw "hosts/${name}.nix: no `mixins = [ ... ];`";

host-final: host-prev:
let
  changes = lib.concatMap (apply host-final session-env) mixins;

  # The environment of your login, from what mixins set with
  # `session-env.NAME.__assign = "value";`. sixos has no such host attribute,
  # so it's taken out here and handed back to the mixins as an argument:
  # /etc/profile (base) and the desktop session export it.
  session-env = (infuse { session-env = { }; } (map (c: { inherit (c) session-env; })
    (builtins.filter (c: builtins.isAttrs c && c ? session-env) changes))).session-env;
in
infuse host-prev (map (c: if builtins.isAttrs c then builtins.removeAttrs c [ "session-env" ] else c) changes)
