# senpai, IRC in the terminal, already set up for my soju bouncer. The config
# is in here, so ~/.config/senpai isn't read; `senpai -config FILE` uses another.
#
# The password is in the keyring (KeePassXC). Save it once with:
#   secret-tool store --label='soju' service senpai
{ desktop-pkgs, ... }:

let
  p = desktop-pkgs;

  config = p.writeText "senpai.scfg" ''
    # the soju bouncer on the home server; it remembers the channels
    address ircs://irc.maezr.org:6697
    nickname maezr
    password-cmd ${p.libsecret}/bin/secret-tool lookup service senpai
  '';

  senpai = p.symlinkJoin {
    name = "senpai-with-config-${p.senpai.version}";
    paths = [ p.senpai ];
    nativeBuildInputs = [ p.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/senpai --add-flags "-config ${config}"
    '';
  };
in
{
  sw.__input.paths.__append = [ senpai ];
}
