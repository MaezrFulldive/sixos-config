# Wi-Fi and wired networks: NetworkManager (`nmtui`), and the D-Bus system bus
# it needs.
# Setting: networkmanager-settings, e.g. { main.dns = "none"; }
{ settings, host, desktop-pkgs, ... }:

let
  networkmanager = desktop-pkgs.networkmanager;
  wpa_supplicant = desktop-pkgs.wpa_supplicant;
in
[{
  sw.__input.paths.__append = [
    networkmanager wpa_supplicant desktop-pkgs.iw   # nmtui, nmcli, wpa_cli, iw
  ];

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

# sixos's own DNS cache; we use each network's DNS servers
{ targets = t: builtins.removeAttrs t [ "dnscache" ]; }
]
