# The package behind mixins/discord-phoenix.nix.
{ lib, runCommand, fetchurl, nodejs_24, brotli, buildFHSEnv, makeDesktopItem
, pin, patcher
, experiments ? false
}:

let
  app = runCommand "discord-phoenix-app-${pin.version}" {
    src = fetchurl { inherit (pin) url sha256; };
    nativeBuildInputs = [ nodejs_24 brotli ];
  } ''
    node ${patcher}/scripts/patchDesktop.ts --platform linux --architecture x64 \
      ${lib.optionalString (!experiments) "--no-experiments"} \
      --input $src --sha256 ${pin.sha256} --output $out

    # make sure that the patcher really changed the program
    brotli -dc $src | tar -xf - files/bin/discord-phoenix
    if cmp -s files/bin/discord-phoenix $out/bin/discord-phoenix; then
      echo "the patcher left Discord Phoenix unchanged" >&2
      exit 1
    fi
  '';

  desktop-item = makeDesktopItem {
    name = "com.discord.libdiscord";
    desktopName = "Discord Phoenix (unofficial)";
    genericName = "Instant Messenger";
    exec = "discord-phoenix %u";
    icon = "internet-chat";
    mimeTypes = [ "x-scheme-handler/discord" ];
    startupWMClass = "com.discord.libdiscord";
    categories = [ "Network" "InstantMessaging" ];
  };
in
# Discord's program expects an ordinary Linux system, with libraries in /usr.
buildFHSEnv {
  pname = "discord-phoenix";
  inherit (pin) version;
  runScript = "${app}/bin/discord-phoenix";

  targetPkgs = p: with p; [
    alsa-lib at-spi2-core cairo cups.lib curl.out dbus.lib expat fontconfig
    gdk-pixbuf glib gtk3 krb5.lib libgbm libglvnd libpulseaudio libva libx11
    libxcb libxcomposite libxcursor libxdamage libxext libxfixes libxkbcommon
    libxrandr mesa nspr nss pango pciutils pipewire speechd-minimal systemdLibs
    vulkan-loader wayland xdg-utils zenity
  ] ++ (with gst_all_1; [   # video
    gstreamer gst-plugins-base gst-plugins-good gst-plugins-bad gst-libav
  ]);

  extraInstallCommands = ''
    mkdir -p $out/share
    ln -s ${desktop-item}/share/applications $out/share/applications
  '';

  meta = {
    description = "Discord's unfinished native client, patched (unofficial)";
    homepage = "https://github.com/Vendicated/DiscordPhoenixPatcher";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
    mainProgram = "discord-phoenix";
  };
}
