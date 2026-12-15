# The timezone, as the environment that says so: for PID 1 and every service
# (patches/sixos/0010), the login shell (/etc/profile) and the desktop
# session.  `zone` is a name from the tz database, "Europe/Berlin".
#
# TZ is the plain name, not a store path, because programs that bring their
# own tables (Chromium, Firefox, Electron: ICU) look the name up in those.
# glibc looks it up in TZDIR, and musl in /etc/zoneinfo without being told;
# the etc-ssl target (./default.nix) makes that link, and /etc/localtime,
# which is what is left after doas has cleared the environment.
desktop-pkgs: zone:

{
  env = {
    TZ = zone;
    TZDIR = "/etc/zoneinfo";
  };
  zoneinfo = "${desktop-pkgs.tzdata}/share/zoneinfo";
  # a misspelled zone would silently be UTC, so it fails the build instead
  localtime = desktop-pkgs.runCommand "localtime" { } ''
    f=${desktop-pkgs.tzdata}/share/zoneinfo/${desktop-pkgs.lib.escapeShellArg zone}
    if [ ! -f "$f" ]; then
      echo "settings.timezone: no timezone called ${zone} (they look like Europe/Berlin)" >&2
      exit 1
    fi
    ln -s "$f" $out
  '';
}
