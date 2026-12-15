# Booting, for the disk layout the installer makes: GRUB on the partition
# labelled ESP, the system on the ext4 partition labelled sixos.
# Settings: root-disk-modules (default [ "nvme" ]; SATA is [ "ahci" "sd_mod"
# ]), console
# More kernel parameters, inline in a host file:
#   { boot.kernel.params.__append = [ "mem_sleep_default=deep" ]; }
{ lib, settings, host, pkgs, desktop-pkgs, has-mixin, ... }:

let
  root-label = "sixos";

  # the compressed copy NixOS uses: 0.9 GB instead of 2 GB
  firmware = desktop-pkgs.compressFirmwareZstd desktop-pkgs.linux-firmware;

  # ext4 isn't built into the kernel; dependencies are added automatically
  initrd-modules = (settings.root-disk-modules or [ "nvme" ]) ++ [ "ext4" ];

  # Put only those modules in the initrd. sixos puts all of them there, which
  # made it 145 MB instead of 2 and slowed every boot. A misspelled module
  # name fails the build.
  initrd-modules-closure = desktop-pkgs.makeModulesClosure {
    kernel = lib.getOutput "modules" host.boot.kernel.package;
    inherit firmware;
    rootModules = initrd-modules;
  };
in

{
  boot.kernel.package.__assign = desktop-pkgs.linuxPackages.kernel;
  boot.kernel.firmware.__assign = [ firmware ];
  boot.kernel.params.__append = [
    "firmware_class.path=/run/booted-system/firmware/lib/firmware"
  ];

  # Boot messages and a login prompt go here; tty1 belongs to ly.
  boot.console-autologin.__assign = false;
  boot.kernel.console.__assign =
    settings.console or { device = if has-mixin "desktop" then "tty2" else "tty1"; };
  boot.initrd.ttys.__assign = { tty1 = null; };

  # Keep trying to mount the disk for up to 30 seconds. It usually works the
  # first time.
  boot.rootfs.label.__assign = root-label;
  boot.initrd.mount-root.__assign = [ ''
    n=0
    until mount -o ro LABEL=${root-label} /root 2>/dev/null; do
      n=$((n + 1))
      if [ $n -ge 300 ]; then
        echo "initrd: LABEL=${root-label} did not appear in 30 seconds; last try:"
        mount -o ro LABEL=${root-label} /root || exit 1
        break
      fi
      usleep 100000
    done
  '' ];
  boot.initrd.insmod.__assign = settings.root-disk-modules or [ "nvme" ];

  boot.initrd.contents."lib/modules".__assign =
    "${initrd-modules-closure}/lib/modules/";

  # sixos waits a fixed 5 seconds here; the retry above makes that unnecessary
  boot.initrd.contents."early/run".__assign = [ ''
    for m in ${lib.concatStringsSep " " initrd-modules}; do
      modprobe $m || true
    done
  '' ];

  # no LVM: it doesn't build with this nixpkgs, and we don't use it
  tags.has-initrd-lvm.__assign = false;

  # copy each new kernel to the ESP, where GRUB reads it
  tags.is-bootloader-grub.__assign = true;
  boot.loader.filesystem.spec.__assign = "LABEL=ESP";

  # Mounting the ESP needs the FAT drivers, and nothing else loads them.
  targets.esp-modules.__assign = host.six.mkOneshot {
    up = pkgs.writeScript "esp-modules-up" ''
      #!${pkgs.runtimeShell}
      for m in vfat nls_cp437 nls_iso8859_1; do
        /run/current-system/boot/modprobe-wrapped $m || true
      done
      true
    '';
  };
}
