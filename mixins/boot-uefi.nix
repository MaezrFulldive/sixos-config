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
{ lib, settings, host, pkgs, desktop-pkgs, has-mixin, ... }:

let
  # The label of the root partition: boot.rootfs.label, and the mount the
  # initrd does below.
  root-label = "sixos";

  # The firmware is the zstd-compressed copy NixOS itself uses (0.9 GB instead
  # of 2 GB; the kernel decompresses it).  It is on cache.nixos.org too,
  # because the NixOS ISOs contain it.
  firmware = desktop-pkgs.compressFirmwareZstd desktop-pkgs.linux-firmware;

  # Every module the initrd loads: the root disk's driver, and ext4 for the
  # root filesystem itself (the nixpkgs kernel builds ext4 as a module, not
  # into the image).  modprobe pulls in each one's dependencies -- nvme wants
  # nvme-core, nvme-keyring, nvme-auth and hkdf; ext4 wants jbd2, mbcache and
  # crc16 -- so those need not be listed.
  initrd-modules = (settings.root-disk-modules or [ "nvme" ]) ++ [ "ext4" ];

  # Only those modules and their dependencies, instead of all 8600 of them.
  #
  # sixos puts the machine's *whole* module tree in the initrd
  # (tags/has-initrd/overlays.nix sets boot.initrd.contents."lib/modules" to
  # ${boot.kernel.modules}/lib/modules/, with a FIXME saying it ought to use
  # makeModulesClosure).  On this machine that is 142 MB of amdgpu, nouveau,
  # xe, xfs and every USB sound card ever made, inside an initrd whose entire
  # job is to modprobe one disk driver and mount one partition.  GRUB reads
  # all of it off the FAT partition through UEFI block I/O before the kernel
  # even starts, and the kernel then unpacks it into RAM.
  #
  # The closure of `initrd-modules` is 0.6 MB, which takes the initrd from
  # 145 MB to about 2 MB (busybox is most of what is left).  `deploy` copies
  # the kernel and initrd to the ESP twice over, so a rebuild writes ~30 MB
  # to the FAT partition instead of ~320 MB.
  #
  # `allowMissing` is left at false on purpose: a module name that the kernel
  # has no module for -- a typo in `root-disk-modules`, say -- must fail the
  # build, not quietly produce an initrd that cannot find the disk.  (Missing
  # *firmware* only warns either way, and no disk driver asks for any.)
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
  #
  # The mount is retried rather than attempted once after a fixed sleep (see
  # early/run below).  Retrying the mount itself is the whole of the wait:
  # the thing being waited for *is* "the root filesystem can be mounted", so
  # there is no separate readiness check that could be wrong about it.  The
  # disk is normally there on the first try; a disk that needs longer gets up
  # to thirty seconds, and then one last attempt whose error is left on the
  # screen before the initrd drops to a shell.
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

  # Ship only the modules the initrd loads (see initrd-modules-closure above).
  boot.initrd.contents."lib/modules".__assign =
    "${initrd-modules-closure}/lib/modules/";

  # Load those modules -- and then nothing, where upstream has
  # `sleep 5  # yuck`.
  #
  # That sleep is five seconds of every boot, spent whether or not the disk
  # is ready: nvme's probe on this machine finishes in well under a tenth of
  # it.  mount-root above is appended to this script and retries the mount,
  # so the boot goes on the moment the disk is actually there and still waits
  # longer than five seconds for one that is genuinely slow.
  boot.initrd.contents."early/run".__assign = [ ''
    for m in ${lib.concatStringsSep " " initrd-modules}; do
      modprobe $m || true
    done
  '' ];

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
