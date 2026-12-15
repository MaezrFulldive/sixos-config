# NetworkManager. Connections are in /etc/NetworkManager/system-connections.
# Any local user may change the network; set `auth-polkit` to "root-only" to
# change that. There's no udevd, so it uses libudev-zero, changed here to also
# list network cards. No VPN plugins.
{ lib, pkgs, six, targets
, package ? desktop-pkgs.networkmanager
, libudev-zero ? desktop-pkgs.libudev-zero.overrideAttrs (old: {
    pname = "libudev-zero-with-net";
    postPatch = (old.postPatch or "") + ''
      substituteInPlace udev_enumerate.c \
        --replace-fail '{ "/sys/dev/block", "/sys/dev/char", NULL }' \
                       '{ "/sys/dev/block", "/sys/dev/char", "/sys/class/net", NULL }'
    '';
  })
, settings ? { }   # merged into NetworkManager.conf, e.g. { main.dns = "none"; }
, after ? [ ]      # the D-Bus system bus and wpa_supplicant
, desktop-pkgs ? (import ../../../lib/sources.nix).desktop-pkgs
}:
let
  conf = pkgs.writeText "NetworkManager.conf" (lib.generators.toINI { } (lib.recursiveUpdate {
    main = {
      plugins = "keyfile";
      dhcp = "internal";
      dns = "default";         # use the DNS servers DHCP hands out ...
      rc-manager = "file";     # ... and write them to /etc/resolv.conf
      auth-polkit = "false";
      hostname-mode = "none";  # the host name comes from the configuration
    };
    logging.level = "INFO";
    device."wifi.backend" = "wpa_supplicant";
  } settings));
in
six.mkFunnel {
  run = pkgs.writeScript "networkmanager-run" ''
    #!${pkgs.runtimeShell}
    exec 2>&1
    ${pkgs.busybox}/bin/mkdir -p /var/lib/NetworkManager /etc/NetworkManager/conf.d
    ${pkgs.busybox}/bin/mkdir -p -m 0700 /etc/NetworkManager/system-connections
    export LD_LIBRARY_PATH=${libudev-zero}/lib
    exec ${package}/bin/NetworkManager --no-daemon --config=${conf}
  '';
  passthru.after = [ targets.global.coldplug ] ++ after;
}
