# sixos-config

[![Test](https://github.com/MaezrFulldive/sixos-config/actions/workflows/test.yml/badge.svg)](https://github.com/MaezrFulldive/sixos-config/actions/workflows/test.yml)

A Linux laptop without systemd, described in a few files you can read.

It has NixOS's packages, the [s6](https://skarnet.org/software/s6/) init
system, and a fast Wayland desktop. It's built on
[sixos](https://codeberg.org/amjoseph/sixos) by amjoseph; this repository
adds what a laptop needs: a login screen, a desktop, Wi-Fi, sound, touch, a
fingerprint reader and an installer.

**It's early.** It runs on my two ThinkPads. The disk isn't encrypted, there's
no Bluetooth, and it takes over the whole disk.

## Try it

1. Download the installer from
   [sixos-laptop](https://github.com/MaezrFulldive/sixos-laptop/releases) and
   put it on a USB stick.
2. Follow the [user guide](docs/user-guide.md).

## What a machine looks like

```nix
{ mixins, profiles, ... }:

{
  settings = {
    username = "me";
    timezone = "Europe/Berlin";
    packages = pkgs: with pkgs; [ thunderbird ];
  };

  mixins = profiles.laptop ++ (with mixins; [ firefox dev ]);
}
```

Change it, run `sixos-rebuild switch`, and the system matches the file. If it
goes wrong, the previous system is still in the boot menu.

## Read more

- [User guide](docs/user-guide.md): install it and use it
- [Changing your system](docs/configuring.md): settings, programs, services
- [How it works](docs/how-it-works.md): for the curious, and for NixOS users

## Versions

Updated every Monday, if the tests pass.

<!-- pins:begin -->
| what | from | pinned revision |
| ---- | ---- | --------------- |
| sixos | [codeberg.org/amjoseph/sixos](https://codeberg.org/amjoseph/sixos) `master` | [`26c564b4b4c1`](https://codeberg.org/amjoseph/sixos/commit/26c564b4b4c1957259b065636e71f4ef87da0295) |
| kernel, firmware, ly, mango, desktop | nixpkgs `nixos-unstable` | [`a349d4b3ce42`](https://github.com/NixOS/nixpkgs/commit/a349d4b3ce421fa2a68b233bf13609665ebf0884) |
| base system (s6, busybox, doas, nix) | nixpkgs, as pinned by sixos | [`38edd08881ce`](https://github.com/NixOS/nixpkgs/commit/38edd08881ce4dc24056eec173b43587a93c990f) |
| Claude Code (mixins/dev.nix) | [downloads.claude.ai](https://downloads.claude.ai/claude-code-releases/2.1.347/manifest.zst.json) `latest` | `2.1.347` |
| fingerprint driver (mixins/fingerprint.nix) | [github.com/MaezrFulldive/thinkpadx280-fprintd](https://github.com/MaezrFulldive/thinkpadx280-fprintd) `main` | [`9d8a7c8ee39e`](https://github.com/MaezrFulldive/thinkpadx280-fprintd/commit/9d8a7c8ee39ed2c94eac4cd098a5163885d31090) |
| Septabee (mixins/art/default.nix) | [github.com/MaezrFulldive/septabee-nix](https://github.com/MaezrFulldive/septabee-nix) `main` | [`4598ad0e908f`](https://github.com/MaezrFulldive/septabee-nix/commit/4598ad0e908f199dd90b80d0078f252d92e43bfa) |
| Discord Phoenix (mixins/discord-phoenix.nix) | [github.com/Nishimara/nix-discord-phoenix-patched](https://github.com/Nishimara/nix-discord-phoenix-patched) `main` | [`26f466bed518`](https://github.com/Nishimara/nix-discord-phoenix-patched/commit/26f466bed5184ef92f1da44a45e8a962cdf0011e) |
| DiscordPhoenixPatcher (mixins/discord-phoenix.nix) | [github.com/Vendicated/DiscordPhoenixPatcher](https://github.com/Vendicated/DiscordPhoenixPatcher) `main` | [`7c23b6f90895`](https://github.com/Vendicated/DiscordPhoenixPatcher/commit/7c23b6f9089541c945c53e6f17e3625af518eba9) |
| zsh-helix-mode (mixins/personal.nix) | [github.com/Multirious/zsh-helix-mode](https://github.com/Multirious/zsh-helix-mode) `main` | [`e8d4940588f9`](https://github.com/Multirious/zsh-helix-mode/commit/e8d4940588f9809ab5658aa7c9c664921d547879) |
<!-- pins:end -->

## License

GPL-3.0 ([COPYING](COPYING)), like sixos.
