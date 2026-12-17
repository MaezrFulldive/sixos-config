# senpai, IRC in the terminal.
# Setting: senpai-settings  what `man 5 senpai` lists, as attributes:
#   senpai-settings = {
#     address = "ircs://irc.example.org:6697";
#     highlight = [ "me" "my-project" ];   # a list is several words
#     colors.prompt = 2;                   # a set is a { block }
#   };
# Without it, senpai reads ~/.config/senpai as usual.
{ lib, settings, desktop-pkgs, ... }:

let
  p = desktop-pkgs;

  word = v:
    if builtins.isBool v then lib.boolToString v
    else if builtins.isInt v then toString v
    else ''"${lib.escape [ "\\" "\"" ] v}"'';

  to-scfg = attrs: lib.concatStrings (lib.mapAttrsToList
    (key: v:
      if builtins.isAttrs v then "${key} {\n${to-scfg v}}\n"
      else "${key} ${lib.concatMapStringsSep " " word (lib.toList v)}\n")
    attrs);

  config = p.writeText "senpai.scfg" (to-scfg settings.senpai-settings);

  # secret-tool is there for password-cmd
  configured = p.symlinkJoin {
    name = "senpai-with-config-${p.senpai.version}";
    paths = [ p.senpai ];
    nativeBuildInputs = [ p.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/senpai \
        --add-flags "-config ${config}" \
        --suffix PATH : ${p.libsecret}/bin
    '';
  };
in
{
  sw.__input.paths.__append = [ (if settings ? senpai-settings then configured else p.senpai) ];
}
