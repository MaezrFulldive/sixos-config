# Everything we download, as pinned in pins.json. scripts/update-pins.py
# changes the pins; nothing here should have a hash of its own.
let
  pins = builtins.fromJSON (builtins.readFile ../pins.json);

  sixos-upstream = builtins.fetchTarball {
    name = "sixos-upstream";
    url = "${pins.sixos.url}/archive/${pins.sixos.rev}.tar.gz";
    inherit (pins.sixos) sha256;
  };

  # the old nixpkgs that sixos itself uses: s6, busybox, doas
  nixpkgs-path = builtins.fetchTarball {
    name = "nixpkgs-base";
    inherit (pins.nixpkgs-base) url sha256;
  };

  # the current nixpkgs, for nearly everything else
  nixpkgs-desktop-path = builtins.fetchTarball {
    name = "nixpkgs-desktop";
    url = "${pins.nixpkgs-desktop.url}/archive/${pins.nixpkgs-desktop.rev}.tar.gz";
    inherit (pins.nixpkgs-desktop) sha256;
  };

  # Claude Code is updated faster than nixpkgs follows, so we give nixpkgs'
  # package a newer manifest. Its file name is in pins.json and must be the
  # one nixpkgs expects: manifest.zst.json on unstable, manifest.json on
  # releases.
  claude-code-manifest = builtins.fetchurl {
    name = "claude-code-manifest.json";
    url = "${pins.claude-code.url}/${pins.claude-code.version}/${pins.claude-code.manifest}";
    inherit (pins.claude-code) sha256;
  };

  claude-code-overlay = final: prev: {
    claude-code = prev.claude-code.override {
      manifest = builtins.fromJSON (builtins.readFile claude-code-manifest);
    };
  };

  desktop-pkgs = import nixpkgs-desktop-path {
    localSystem = "x86_64-linux";
    # Software that isn't free has to be listed here to be allowed.
    config.allowUnfreePredicate = p: builtins.elem (p.pname or (builtins.parseDrvName p.name).name) [
      "claude-code"   # mixins/dev.nix
      # nixpkgs asks about both names
      "discord"
      "discord-unwrapped"
      "discord-phoenix"
      # Septabee has no published license
      "septabee"
      "septabee-unwrapped"
    ];
    overlays = [ claude-code-overlay ];
  };

  # the driver for the X280's fingerprint reader
  thinkpadx280-fprintd = builtins.fetchTarball {
    name = "thinkpadx280-fprintd";
    url = "${pins.thinkpadx280-fprintd.url}/archive/${pins.thinkpadx280-fprintd.rev}.tar.gz";
    inherit (pins.thinkpadx280-fprintd) sha256;
  };

  septabee-nix = builtins.fetchTarball {
    name = "septabee-nix";
    url = "${pins.septabee-nix.url}/archive/${pins.septabee-nix.rev}.tar.gz";
    inherit (pins.septabee-nix) sha256;
  };

  discord-phoenix-patcher = builtins.fetchTarball {
    name = "discord-phoenix-patcher";
    url = "${pins.discord-phoenix-patcher.url}/archive/${pins.discord-phoenix-patcher.rev}.tar.gz";
    inherit (pins.discord-phoenix-patcher) sha256;
  };

  # unofficial; see mixins/discord-phoenix.nix
  discord-phoenix = desktop-pkgs.callPackage ./discord-phoenix.nix {
    pin = pins.discord-phoenix;
    patcher = discord-phoenix-patcher;
  };

  zsh-helix-mode = builtins.fetchTarball {
    name = "zsh-helix-mode";
    url = "${pins.zsh-helix-mode.url}/archive/${pins.zsh-helix-mode.rev}.tar.gz";
    inherit (pins.zsh-helix-mode) sha256;
  };

  # sixos with our patches, applied in the order of their names
  patch-dir = ../patches/sixos;
  sixos-path = desktop-pkgs.applyPatches {
    name = "sixos-patched";
    src = sixos-upstream;
    # Older versions of Nix can't fetch a tag by `ref`.
    postPatch = ''
      sed -i -E 's/^([[:space:]]*)ref = "v[^"]*";/\1allRefs = true;/' default.nix
      grep -q 'allRefs = true;' default.nix
      # Upstream's note to AI agents makes Claude's safety filter end the session.
      rm -f AGENTS.md
    '';
    patches = map (name: patch-dir + "/${name}")
      (builtins.sort builtins.lessThan
        (builtins.filter (name: builtins.match ".*\\.patch" name != null)
          (builtins.attrNames (builtins.readDir patch-dir))));
  };

  # A mirror: the original site refuses downloads since December 2026.
  yants-file = builtins.fetchurl {
    url = "https://raw.githubusercontent.com/tvl-fyi/depot/16db5e2cc8fc28d4be9fe2725fcba171ed6fa2d3/nix/yants/default.nix";
    sha256 = "026j3a02gnynv2r95sm9cx0avwhpgcamryyw9rijkmc278lxix8j";
  };
in
{
  inherit pins sixos-upstream sixos-path nixpkgs-path nixpkgs-desktop-path desktop-pkgs yants-file
    thinkpadx280-fprintd septabee-nix zsh-helix-mode
    discord-phoenix;
}
