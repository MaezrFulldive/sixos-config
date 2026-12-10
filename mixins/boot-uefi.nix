# Booting the way sixos-laptop's installer sets up a disk: GRUB (UEFI) on
# the FAT partition labelled ESP, the root filesystem on the ext4 partition
# labelled sixos, and a prebuilt kernel and firmware from desktop-pkgs
# (nothing to compile).
#
# Settings (hosts/<name>.nix):
#   root-disk-modules   kernel modules the initrd loads so the root disk
#                       appears: [ "nvme" ] for NVMe disks (the default),
#                       [ "ahci" "sd_mod" ] for SATA.  The installer detects them.
#   console             the console for kernel messages and the rescue
#                       `login:` prompt: { device = "tty2"; } with the
#                       desktop (tty1 is ly's), else { device = "tty1"; }
#
# More kernel parameters, in an inline mixin:
#   { boot.kernel.params.__append = [ "mem_sleep_default=deep" ]; }
{ settings, host, pkgs, desktop-pkgs, has-mixin, ... }:

{
  # The firmware is the zstd-compressed copy NixOS itself uses (0.9 GB instead
  # of 2 GB; the kernel decompresses it).  It is on cache.nixos.org too,
  # because the NixOS ISOs contain it.
  boot.kernel.package.__assign = desktop-pkgs.linuxPackages.kernel;
  boot.kernel.firmware.__assign = [
    (desktop-pkgs.compressFirmwareZstd desktop-pkgs.linux-firmware)
  ];
  boot.kernel.params.__append = [
    "firmware_class.path=/run/booted-system/firmware/lib/firmware"
  ];

  # Boot messages and the rescue `login:` prompt go to `console`, leaving tty1
  # free for ly.  With console-autologin = false the console asks for a user
  # name and password instead of giving out a root shell.
  boot.console-autologin.__assign = false;
  boot.kernel.console.__assign =
    settings.console or { device = if has-mixin "desktop" then "tty2" else "tty1"; };
  # where the initrd shows its console (and the disk password prompt, if encrypted)
  boot.initrd.ttys.__assign = { tty1 = null; };

  # Root filesystem = the ext4 partition labelled `sixos`
  # (the initrd's default would be LABEL=boot)
  boot.rootfs.label.__assign = "sixos";
  boot.initrd.mount-root.__assign = [ ''
    mount -o ro LABEL=sixos /root || exit 1
  '' ];
  boot.initrd.insmod.__assign = settings.root-disk-modules or [ "nvme" ];

  # No LVM in the initrd: the root is a plain ext4 partition.  (sixos turns
  # it on by default, but with the base nixpkgs the static lvm2 is built as a
  # library only, without the `dmsetup.static` the initrd wants.)
  tags.has-initrd-lvm.__assign = false;

  # Let `deploy`/`nextboot` copy the kernel and initrd to the EFI partition,
  # which GRUB reads them from.
  tags.is-bootloader-grub.__assign = true;
  boot.loader.filesystem.spec.__assign = "LABEL=ESP";

  # `nextboot` mounts the EFI partition (FAT) with busybox mount, which only
  # tries the filesystems the kernel has loaded; nothing loads FAT before
  # that, so the mount fails with "Invalid argument".  Load it at boot.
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
