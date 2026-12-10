# The locale, for the login shell (/etc/profile) and the desktop session.
# Without LANG everything runs in the "C" locale (foot: "'C' is not a
# UTF-8 locale, falling back to 'C.UTF-8'").
#
# nixpkgs' glibc doesn't read /usr/lib/locale; it finds the locale data in
# LOCALE_ARCHIVE_2_27 (read by every glibc since 2.27, so by both package
# sets' programs).  Only this one locale is in it.
desktop-pkgs: locale:

let
  archive = desktop-pkgs.glibcLocales.override {
    allLocales = false;
    locales = [ "${locale}/${builtins.elemAt (builtins.split "\\." locale) 2}" ];
  };
in
{
  LANG = locale;
  LOCALE_ARCHIVE_2_27 = "${archive}/lib/locale/locale-archive";
}
