# The language. Without it, programs fall back to plain ASCII.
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
