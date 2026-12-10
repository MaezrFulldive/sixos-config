# NetworkManager (`nmtui`, `nmcli`) for Wi-Fi and wired networks, DHCP and
# /etc/resolv.conf.  It and wpa_supplicant talk over the D-Bus system bus.
# (modules/ne/networkmanager, modules/wp/wpa-supplicant, modules/db/dbus-system)
#
# Settings (hosts/<name>.nix):
#   networkmanager-settings   extra NetworkManager.conf settings,
#                             e.g. { main.dns = "none"; }
{ settings, host, desktop-pkgs, ... }:

let
  networkmanager = desktop-pkgs.networkmanager;
  wpa_supplicant = desktop-pkgs.wpa_supplicant;
in
[{
  sw.__input.paths.__append = [
    networkmanager wpa_supplicant desktop-pkgs.iw   # nmtui, nmcli, wpa_cli, iw
  ];

  # D-Bus policies for the system bus (who may own and call which names)
  targets.dbus.__assign = host.services.dbus-system {
    packages = [ networkmanager wpa_supplicant ];
  };
  targets.wpa-supplicant.__assign = host.services.wpa-supplicant {
    package = wpa_supplicant;
    after = [ host.targets.dbus ];
  };
  targets.networkmanager.__assign = host.services.networkmanager {
    package = networkmanager;
    settings = settings.networkmanager-settings or { };
    after = [ host.targets.dbus host.targets.wpa-supplicant ];
  };
}

# sixos runs a local DNS cache by default; here NetworkManager writes the
# DNS servers each network hands out to /etc/resolv.conf instead.
{ targets = t: builtins.removeAttrs t [ "dnscache" ]; }
]
