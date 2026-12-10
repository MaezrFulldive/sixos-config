# Several machines

This repository describes all your machines. Each machine is one file in
`hosts/`, and the file name is its host name:

```
/etc/sixos/hosts/slave1.nix     ->  nix-build /etc/sixos -A hosts.slave1.configuration
/etc/sixos/hosts/falcon.nix     ->  nix-build /etc/sixos -A hosts.falcon.configuration
```

Every machine has the same `/etc/sixos`, a clone of this repository, and
`sixos-rebuild` builds the host named after the machine it runs on. Change
it anywhere, push, and `sixos-rebuild switch --update` on each machine
pulls the change and switches to it.

Settings are shared at three levels, from most to least common:

| shared by | where | NixOS equivalent |
| --- | --- | --- |
| a kind of machine | a profile in `profiles/`: `common` (every machine), `server`, `laptop` ([mixins.md](mixins.md#profiles)) | a shared module everyone imports |
| some machines | a mixin in `mixins/`, listed in those hosts or profiles ([mixins.md](mixins.md)) | `imports = [ ./gaming.nix ]` |
| one machine | an inline mixin at the end of its list | its `configuration.nix` |
| every machine, unconditionally | `site/overlay.nix` | |

## Add a machine

The simplest way: run the installer on the new machine's live USB and
answer `desktop` (say) to the host-name question. It writes
`hosts/desktop.nix` from your answers into the clone it installs; commit and
push it from there after the first boot.

Or write it yourself, before installing:

```nix
# hosts/desktop.nix
{ mixins, profiles, ... }:

{
  settings = {
    username = "me";
    root-disk-modules = [ "ahci" "sd_mod" ];   # SATA disk
    packages = pkgs: with pkgs; [ thunderbird ];
  };

  mixins = profiles.laptop ++ [ mixins.dev ];
}
```

A server: `mixins = profiles.server;` (the generic default plus sshd, no
desktop).

## Every machine: `site/overlay.nix`

[`site/overlay.nix`](../site/overlay.nix) is a list of overlays over the
whole site (all hosts at once). With `infuse` and `__values` ("each host"),
something for every machine looks like this:

```nix
{ infuse, ... }: [
  (site-final: site-prev: infuse site-prev {
    hosts.__values.etc.hosts."192.168.1.10".__assign = [ "nas" ];
  })
]
```

Usually a mixin that every host lists is simpler. The overlay is for
machines that use no mixins (written from scratch), or for things that need
to see every host, such as each host's address for the others'
`/etc/hosts`: `site-final.hosts.<name>` is any other machine.

## Tags

sixos has a built-in mechanism for per-hardware settings: **tags**. A host
sets a tag to true and gets that tag's overlays. The `boot-uefi` mixin uses
`tags.is-bootloader-grub` (which makes `deploy` copy the kernel and initrd
to the EFI partition). sixos's own tags are in its `tags/` directory (CPU
architectures, bootloaders, Apple Silicon...). You can define your own in
[`site/tags.nix`](../site/tags.nix), but for your own groupings, mixins are
simpler.

## Pushing updates from one machine to another

Building on your fastest machine and copying the result to the others
needs the `sshd` mixin on the receiving machine and an ssh key in its
`/root/.ssh/authorized_keys` (the installer's `--ssh-key` puts one there):

```sh
nix-build /etc/sixos -A hosts.desktop.configuration
nix copy --no-check-sigs --to ssh://root@desktop ./result
ssh root@desktop "$(readlink -f result)/bin/deploy"
```

Pull the same commit into the other machine's `/etc/sixos` too, so its next
`sixos-rebuild` builds what it is running.
