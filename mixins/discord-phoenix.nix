# Discord Phoenix. UNOFFICIAL: this is Discord's unfinished native client,
# patched to skip the check that limits it to invited accounts. Discord
# doesn't support that, and using a modified client may break its terms, so
# your account is at your own risk. In no profile; a host has to ask for it.
#
# Discord's own build is downloaded unchanged, then patched on your machine by
# https://github.com/Vendicated/DiscordPhoenixPatcher. A daily job moves both
# to the newest version (.github/workflows/discord-phoenix.yml).
# Setting: discord-phoenix-experiments, show Discord's Experiments (default
# false)
{ settings, sources, desktop-pkgs, ... }:

{
  sw.__input.paths.__append = [
    (sources.discord-phoenix.override {
      experiments = settings.discord-phoenix-experiments or false;
    })
  ];
}
