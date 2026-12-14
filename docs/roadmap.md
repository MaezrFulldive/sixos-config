# Roadmap

Where this configuration is going, and why. Nothing here is built yet
unless it says so; each section is a piece of work that can be done on its
own, in the order of [the last section](#order).

## The principle: decisions and data

Everything a machine holds is one of two kinds, and each kind gets its own
history:

| | **decisions** | **data** |
| --- | --- | --- |
| what | the Nix configuration, code, hand-written dotfiles, the *structure* of game levels | art, assets, wallpapers, passwords, media, configuration that programs write themselves |
| changed by | a person, on purpose | programs, all the time |
| moves by | commit, then rebuild or pull | sync, in real time |
| history | **git** | **filesystem snapshots** (ZFS or btrfs), Syncthing's file versioning |
| merges | yes: it's text | no: **one writer at a time** |

Two rules follow:

- **Decisions win over data.** Where both set the same thing, the generated
  (Nix) layer is read last or enforced as policy, so it overrides what a
  person or a program saved.
- **Decisions refer to data, they don't contain it.** As `pins.json` names a
  tarball by URL and hash, a project can name its assets by hash in a
  manifest instead of putting binaries in git. Binary files don't go
  through git.

Secrets are data that never leave their machine: only public halves
(WireGuard public keys, Syncthing device IDs, SSH public keys) are in this
repository; services read private keys from files on the host, as sixos's
wireguard service already does (`private-key-filename`).

sixos fits this: it builds services and configuration from decisions and
never manages what's in `/var` or `/srv`, so data is left to whatever we
choose.

## 1. Network: a WireGuard hub

Plain WireGuard, hub and spoke, instead of NetBird: one UDP port, no control
plane to run or trust, the official WireGuard apps on every OS. Considered
and set aside: Headscale (better only with many non-technical users, CGNAT,
or invite links), keeping NetBird.

- **The hub is the storage server.** The home connection has a public IP, so
  its only public port is WireGuard's.
- **Three groups, one address range each,** with the hub's nftables deciding
  what each may reach (example ranges):

  | group | range | may reach |
  | --- | --- | --- |
  | `mine` | `10.100.0.0/24` | everything, both servers' admin side |
  | `friends` (3–4 people, projects) | `10.100.1.0/24` | git, the lock server, project Syncthing, Jellyfin, private test game servers |
  | `family` | `10.100.2.0/24` | Jellyfin |

- **No peer-to-peer:** the hub forwards only from `mine`; everyone else
  reaches services on the hub and nothing else.
- **Split tunnels:** everyone but me routes only the service addresses
  (`AllowedIPs`), not their whole internet connection.
- **Keys:** friends generate their own and send the public key; family get a
  generated config or QR code.
- **Generated from the site:** peers, addresses and the firewall come from
  `site/subnets.nix` and the hosts, so adding a person is a commit and a
  rebuild. Non-sixos peers get their `.conf` / QR code generated too.
- Until the storage server runs sixos, the same layout is written by hand
  for Debian, then moved into the site.

## 2. Two servers, three trust zones

| | storage server | performance server |
| --- | --- | --- |
| zone | private, and the WireGuard hub | public |
| public ports | WireGuard | Minecraft, XMPP, test game servers |
| holds | Jellyfin, media, large projects, git, the lock server, Syncthing, snapshots, taskchampion-sync-server | Minecraft (Crafty), XMPP, game test servers |
| admin | over the tunnel | over the tunnel only (SSH, Crafty's panel) |

- **Separate machines on one LAN aren't separated.** The performance server
  must not be able to open connections to the storage server or the rest of
  the LAN: a VLAN or the router's DMZ if the router can, firewall rules on
  both servers otherwise. The servers reach each other only through the
  tunnel.
- **Minecraft** is public through a port forward, in its own container or
  user, with outbound rules so it can't reach the LAN or the tunnel.
- **Jellyfin** is open to the home LAN (the TV) and to the tunnel groups.
  Family watch on their devices with the WireGuard app. Upload bandwidth
  limits how many remote streams work at once, especially transcoded ones.

## 3. Servers onto sixos

The Debian servers drift: set up once, they keep old configurations and
miss the programs used now. On sixos they build from this repository and
its pins (`profiles/server.nix`), like the laptops.

| now (Debian, Docker) | on sixos |
| --- | --- |
| Jellyfin, slskd, Transmission, Samba, Syncthing | nixpkgs packages, as s6 services in `modules/` |
| Taskwarrior | `taskchampion-sync-server` (Taskwarrior 3 keeps tasks in SQLite: sync them through this, not Syncthing) |
| git over SSH | bare repositories behind `git-shell` (my own repos stay plain SSH git) |
| Crafty | probably not in nixpkgs: keep it in a container, with dockerd or podman as an s6 service |

- Data stays where it is (`/srv`, `/var/lib/...`); only configuration comes
  from Nix.
- **The storage server's filesystem becomes ZFS** (or btrfs), with automatic
  snapshots (`sanoid`, or `btrbk` on btrfs): every 15 minutes, hourly, daily.
  That is the history of all data.
- One server at a time, the one with the fewest containers first; Debian and
  sixos machines can run side by side meanwhile.

## 4. Projects: art and levels without conflicts

Syncthing has no locking and binary files don't merge, so two people saving
one file make a `.sync-conflict`. The fix is one writer per file.

- **Start: an outbox per artist.** Each friend has a Syncthing folder only
  they write to (Send Only on their side, Receive Only on mine). I bring
  their files into the project. No conflicts are possible.
- **Then: locking in the game's editor**, so artists open only what is free
  or mergeable. A small lock server on the storage server, on the tunnel:
  - per file it records **who holds it, until when, and the hash of the
    newest version**;
  - opening a file asks for the lock; editing is allowed only when it's
    granted **and** the local file's hash matches the newest one (otherwise:
    "locked by …" or "waiting for sync", since Syncthing isn't instant);
  - saving or closing reports the new hash and releases the lock;
  - locks are **leases**, renewed while the editor is open, so a sleeping
    laptop doesn't hold one forever;
  - mergeable text files (scenes, scripts) skip locks and go through git.
- **Levels:** one scene file per level, one owner each.
- **History of assets:** the storage server's snapshots. If a build must name
  its exact assets, a manifest of hashes in git.

## 5. Dotfiles: live, with a generated layer

Dotfiles start as the read-only copy in the current generation, where every
edit needs a rebuild; `dotfiles-live` moves a program's to the clone itself.
The live links are done, the generated layer is not.

- **Live links: built.** `~/.config/<program>` links to
  `/etc/sixos/dotfiles/<program>` for every program in `dotfiles-live`
  (`slave1`: `zsh`); root keeps the generation's copy, and a machine with no
  clone at `/etc/sixos` falls back to it too. Edits apply on save; git is
  their history; commit when ready. `/etc/sixos` is already owned by me (the
  `sixos-config-owner` target), so anything running as me can change the next
  rebuild -- which on a one-user laptop with doas changes nothing real.
- **Generated layer:** mixins add to `dotfiles-generated.<program>`, built
  into `/run/current-system/etc/dotfiles-generated/`. The live file includes
  it **as its last line**, so Nix wins and the generated part rolls back with
  the system. For per-machine things: mango's monitors, qutebrowser's zoom.
  (The touch settings are already per-machine, as the `touchscreen` mixin:
  leave it out and nothing interprets a touch. mango itself keeps its touch
  patch either way, so every host shares one build.)
  `/etc/mango/sixos.conf` moves there, and mango's `source=` line to the end.
- **Checks:** the mixin fails the build if a program has a generated layer but
  its live file doesn't include it.
- Watch out for: programs without includes (Helix: live only, it's one
  config everywhere anyway); "last wins" isn't universal (mango's `bind=`
  lines add up, so binds live in one layer only).
- **Link directories, never single files:** programs save by writing a
  temporary file and renaming it, which replaces a linked file but stays
  inside a linked directory.

## 6. Graphical programs

Four groups, each handled differently:

| group | how | programs |
| --- | --- | --- |
| reads its config only | live link + generated include | foot, mako, mango, Helix, Taskwarrior (`taskrc`), qutebrowser (`config.py`) |
| writes a clean config | live link to a synced folder, or the repo with a `.gitignore` for state | KeePassXC (`keepassxc.ini`) |
| settings mixed with state | not tracked; Nix sets what matters through the program's **policy layer** (Firefox `policies.json`, Chromium managed policies, dconf locks, KDE `[$i]`) | Discord, Obsidian, Brave (until dropped) |
| desktop-wide | generated into `XDG_CONFIG_DIRS` (already `${sw}/etc/xdg`), dconf system database | GTK/Qt theme, cursor, fonts, dark mode, default applications |

Per program:

- **qutebrowser** replaces Brave: `autoconfig.yml` off, so `:set` doesn't
  make a second, hidden configuration; passwords through KeePassXC
  (`qute-keepassxc`); bookmarks exported from Brave.
- **KeePassXC:** the database is data, in Syncthing (KeePassXC can merge two
  copies of a database).
- **Obsidian:** each vault's `.obsidian/` holds the settings that matter and
  syncs with the vault; Nix adds only a wrapper with Wayland flags.
- **Discord:** a wrapper with Wayland flags; a client like Vesktop would have
  a configuration worth linking.
- **Syncthing:** device IDs and the folders generated from the site, so every
  machine knows the others; each keeps its own keys.

## 7. Faster tools: Lix and the launcher

Measured on 2026-12-11 on the Arch laptop, with warm caches. The percentages
are how much less time Lix or instantMENU takes.

**Lix replaces Nix** for the nix-daemon (`mixins/base/default.nix`) and the
system's `nix` command, taken from the desktop nixpkgs (`lix` there is 2.94,
`lixPackageSets.latest.lix` 2.95). Use the same Lix on the dev machine and in
CI so one evaluator builds and tests everything. Both hosts already evaluate
to the same derivations under Lix as under Nix 2.36, without warnings.

Both already come from one place: `nix-package` in `mixins/base`, now the
desktop nixpkgs' Nix (2.34). So this is a one-line change.

| evaluating | vs Nix 2.18 (the base nixpkgs') | vs Nix 2.36 (latest) |
| --- | --- | --- |
| `hello` | ~190 → ~175 ms, **9% faster** | ~200 → ~175 ms, **13% faster** |
| `firefox` | ~1.1 → ~0.9 s, **17% faster** | ~1.0 → ~0.9 s, **11% faster** |
| a host here (falcon) | ~3.5 → ~2.5 s, **29% faster** (1.4×) | ~3.6 → ~2.5 s, **30% faster** (1.4×) |
| memory, falcon | ~1.1 → ~0.9 GB, **18% less** | ~0.7 → ~0.9 GB, **35% more** |

- After switching, check whether the `allRefs` workaround in
  `lib/sources.nix` is still needed.
- Snix (git main) can't evaluate this repository: `lib/sources.nix` imports
  the patched sixos built by `applyPatches` (import from derivation), and
  Snix's evaluator can't build. On nixpkgs alone it was 3.5–6× slower than
  Lix. Not ready.

**instantMENU as the menu — done** (`mixins/desktop/menu`,
[mixins-reference.md](mixins-reference.md#the-menu)): it is the launcher,
the clipboard history and a dozen utilities besides, and rofi is gone. It is
packaged in `mixins/desktop/packages.nix` rather than `site/overlay.nix`,
next to mango, since nothing outside the desktop uses it. The Wayland
backend is the one in use; it was never measured against rofi, which is now
moot. The measurements that led here:

| | vs tofi, default (~30 ms) | vs tofi with a font file path (~17 ms) |
| --- | --- | --- |
| instantMENU, X11 on Xwayland (~10 ms) | **67% faster** (3×) | **42% faster** (1.7×) |
| instantMENU, Wayland (~13 ms) | **55% faster** (2.2×) | **20% faster** (1.25×) |

- With 100k items: instantMENU ~14 ms, tofi ~85–100 ms, about 85% faster
  (6–7×). Not quite fair: instantMENU opens at once and streams the list in;
  tofi loads all of it first.
- Terminal menus for comparison: footclient + fzy ~23 ms, footclient + fzf
  ~35 ms; plain `foot` adds ~12 ms over `footclient`.
- Everything except tofi on large lists opens within about three frames at
  60 Hz, so this is a small win for daily use.
- instantMENU (a Rust rewrite, Wayland and X11) isn't in nixpkgs; it is
  built here from the `v5.2.4` tag with `cargoHash`, which is upstream's own
  flake derivation written out for a repository that pins by hash.

## Order

1. **The WireGuard hub** on the storage server (Debian for now): the three
   groups, nftables, split tunnels, configs and QR codes.
2. **Isolate the performance server** (VLAN/DMZ or firewall), Minecraft's
   outbound rules, Crafty's panel behind the tunnel.
3. **Jellyfin** for the family group and the home LAN.
4. **Projects:** artists' outboxes, git over the tunnel; the lock server and
   editor tooling later.
5. **Servers onto sixos**, one at a time, the storage server onto ZFS with
   snapshots.
6. ~~Live dotfiles~~ (done: `dotfiles-live`) **and the generated layer**,
   then the graphical programs.

Independent of the rest, and small: **Lix** whenever there's time (one
change plus the VM test).

## Open questions

- Can the router do VLANs or a DMZ (is it OpenWrt)? Decides whether the
  performance server is isolated by the network or only by firewalls.
- What filesystem is the storage server on now, and where does its data go
  while it moves to ZFS?
- Which engine are the games in? (Godot's scenes are text and mostly merge;
  Unity/Unreal levels would be locked like art.)
