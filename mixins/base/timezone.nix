# The timezone, e.g. "Europe/Berlin". TZ is the plain name because browsers
# look it up in their own tables; everything else finds it through
# /etc/zoneinfo. /etc/localtime is for commands run with doas, which clears
# TZ.
desktop-pkgs: zone:

{
  env = {
    TZ = zone;
    TZDIR = "/etc/zoneinfo";
  };
  zoneinfo = "${desktop-pkgs.tzdata}/share/zoneinfo";
  # fail the build on a typo, instead of silently using UTC
  localtime = desktop-pkgs.runCommand "localtime" { } ''
    f=${desktop-pkgs.tzdata}/share/zoneinfo/${desktop-pkgs.lib.escapeShellArg zone}
    if [ ! -f "$f" ]; then
      echo "settings.timezone: no timezone called ${zone} (they look like Europe/Berlin)" >&2
      exit 1
    fi
    ln -s "$f" $out
  '';
}
