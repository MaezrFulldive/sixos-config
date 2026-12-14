# Every external source this repo uses, read from ../pins.json.
#
# pins.json is rewritten by scripts/update-pins.py (run weekly by
# .github/workflows/update.yml), so nothing in here should hard-code a URL,
# revision or hash.
let
  pins = builtins.fromJSON (builtins.readFile ../pins.json);

  # Upstream sixos, unmodified
  sixos-upstream = builtins.fetchTarball {
    name = "sixos-upstream";
    url = "${pins.sixos.url}/archive/${pins.sixos.rev}.tar.gz";
    inherit (pins.sixos) sha256;
  };

  # The nixpkgs revision upstream sixos pins in its own default.nix.  Used for
  # the base system (s6, s6-rc, busybox, doas, nix).
  nixpkgs-path = builtins.fetchTarball {
    name = "nixpkgs-base";
    inherit (pins.nixpkgs-base) url sha256;
  };

  # A current NixOS release.  Used for the kernel, firmware, ly, mango, the
  # desktop programs, and the installer/test tools.
  nixpkgs-desktop-path = builtins.fetchTarball {
    name = "nixpkgs-desktop";
    url = "${pins.nixpkgs-desktop.url}/archive/${pins.nixpkgs-desktop.rev}.tar.gz";
    inherit (pins.nixpkgs-desktop) sha256;
  };

  desktop-pkgs = import nixpkgs-desktop-path {
    localSystem = "x86_64-linux";
    # Programs that aren't free software are refused unless listed here.
    config.allowUnfreePredicate = p: builtins.elem (p.pname or (builtins.parseDrvName p.name).name) [
      "claude-code"   # mixins/dev.nix
      "discord"       # mixins/apps.nix
      # mixins/art: upstream publishes no license for Septabee, so
      # septabee-nix marks it unfree (both the FHS wrapper and the archive)
      "septabee"
      "septabee-unwrapped"
    ];
    overlays = [ ];
  };

  # libfprint with the validity/VCSFW driver, for the ThinkPad X280's
  # fingerprint reader (06cb:009a) and its relatives; mixins/fingerprint.nix
  thinkpadx280-fprintd = builtins.fetchTarball {
    name = "thinkpadx280-fprintd";
    url = "${pins.thinkpadx280-fprintd.url}/archive/${pins.thinkpadx280-fprintd.rev}.tar.gz";
    inherit (pins.thinkpadx280-fprintd) sha256;
  };

  # Septabee, packaged in its own repository: it downloads upstream's own
  # prebuilt Linux build and checks it against the hash pinned there, so a
  # new machine needs nothing put in its store by hand.  mixins/art/default.nix
  septabee-nix = builtins.fetchTarball {
    name = "septabee-nix";
    url = "${pins.septabee-nix.url}/archive/${pins.septabee-nix.rev}.tar.gz";
    inherit (pins.septabee-nix) sha256;
  };

  # Helix's keybindings for zsh, as a plugin to source.  Taste, not
  # function, so it is mixins/personal.nix that builds it, with its own
  # default.nix (which installs the .zsh files into share/zsh-helix-mode).
  zsh-helix-mode = builtins.fetchTarball {
    name = "zsh-helix-mode";
    url = "${pins.zsh-helix-mode.url}/archive/${pins.zsh-helix-mode.rev}.tar.gz";
    inherit (pins.zsh-helix-mode) sha256;
  };

  # Upstream sixos plus the patches in ../patches/sixos, applied in file-name
  # order.  If upstream changes so much that a patch no longer applies, this
  # derivation fails and so does CI.
  patch-dir = ../patches/sixos;
  sixos-path = desktop-pkgs.applyPatches {
    name = "sixos-patched";
    src = sixos-upstream;
    # sixos fetches infuse with `ref = "v2.7"` (a tag).  Older Nix versions
    # -- the ones the installer and a machine that hasn't switched to this
    # configuration yet still run -- take a ref for a branch name, so git
    # fails ("couldn't find remote ref refs/heads/v2.7", exit code 128).
    # Fetching all refs finds the pinned rev with any Nix version.
    postPatch = ''
      sed -i -E 's/^([[:space:]]*)ref = "v[^"]*";/\1allRefs = true;/' default.nix
      grep -q 'allRefs = true;' default.nix
    '';
    patches = map (name: patch-dir + "/${name}")
      (builtins.sort builtins.lessThan
        (builtins.filter (name: builtins.match ".*\\.patch" name != null)
          (builtins.attrNames (builtins.readDir patch-dir))));
  };

  # yants (type checks), which sixos fetches from code.tvl.fyi.  That site
  # refuses downloads (HTTP 403) since December 2026, so take the same file,
  # with the same hash, from its GitHub mirror.
  yants-file = builtins.fetchurl {
    url = "https://raw.githubusercontent.com/tvl-fyi/depot/16db5e2cc8fc28d4be9fe2725fcba171ed6fa2d3/nix/yants/default.nix";
    sha256 = "026j3a02gnynv2r95sm9cx0avwhpgcamryyw9rijkmc278lxix8j";
  };
in
{
  inherit pins sixos-upstream sixos-path nixpkgs-path nixpkgs-desktop-path desktop-pkgs yants-file
    thinkpadx280-fprintd septabee-nix zsh-helix-mode;
}
