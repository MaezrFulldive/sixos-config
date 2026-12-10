# Enough to repair or reinstall the system from its own console, with no
# second computer: editors, git, disks, a text browser.  (vim, less, wget
# come with the base mixin; nmtui with network.)
{ desktop-pkgs, ... }:

{
  sw.__input.paths.__append = with desktop-pkgs; [
    git curl openssh rsync                # ssh/scp (the client only)
    nano htop tmux file tree jq ripgrep ncdu lsof
    w3m                                   # a text web browser (captive portals, docs)
    util-linux e2fsprogs dosfstools gptfdisk parted efibootmgr   # disks and boot
    pciutils usbutils                     # lspci, lsusb
    unzip zip xz zstd
  ];
}
