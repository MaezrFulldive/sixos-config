# `sixos-rebuild switch` and friends: build this machine's configuration
# (hosts/<host>.nix in /etc/sixos, a clone of sixos-config) and switch to it
# (docs/configuring.md).
{ desktop-pkgs, ... }:

let
  git = "${desktop-pkgs.git}/bin/git";
in
desktop-pkgs.writeShellScriptBin "sixos-rebuild" ''
  set -eu
  usage() {
    cat <<'EOF'
  Usage: sixos-rebuild ACTION [--host NAME] [--update] [--config DIR]

  Builds this machine's configuration, hosts/HOST.nix in /etc/sixos (a git
  clone of sixos-config), then:

    switch        switch to it now, and boot it from now on
    boot          boot it from the next boot on
    test          switch to it now, until the next reboot
    build         only build it (prints its store path)
    dry-activate  show which services would start, stop or restart

  Options:
    --host NAME   build hosts/NAME.nix (default: the machine's host name)
    --update      first pull the newest commits of /etc/sixos's branch
                  (git pull --ff-only): the latest tested sixos and nixpkgs,
                  and your changes from other machines
    --config DIR  build from DIR instead of /etc/sixos (or $SIXOS_CONFIG),
                  e.g. your own clone of sixos-config, to try a change

  Run it as your user: it builds as you and asks doas for the steps that
  need root.  A service whose configuration only changed is not restarted
  (s6-rc-update does not do that), so a switch leaves it running the old
  one and your mango session survives: restart it with
  `doas s6-svc -r /run/service/NAME`, or reboot.
  EOF
  }
  die() { echo "sixos-rebuild: $*" >&2; exit 1; }

  action=''${1:-}
  [ $# -gt 0 ] && shift
  host=$(cat /proc/sys/kernel/hostname)
  update=""
  config=''${SIXOS_CONFIG:-/etc/sixos}
  while [ $# -gt 0 ]; do
    case "$1" in
      --host) host=$2; shift 2 ;;
      --update) update=1; shift ;;
      --config|--source) config=$2; shift 2 ;;
      *) usage >&2; exit 1 ;;
    esac
  done
  case "$action" in
    switch) step=deploy ;;
    boot) step=nextboot ;;
    test) step=activate ;;
    dry-activate) step=dry-activate ;;
    build) step= ;;
    -h|--help|help) usage; exit 0 ;;
    *) usage >&2; exit 1 ;;
  esac
  [ "$(id -u)" != 0 ] || die "run it as your user, not with doas (it uses doas itself)"
  [ -d "$config" ] || die "$config does not exist"
  config=$(realpath "$config")
  if [ ! -f "$config/hosts/$host.nix" ]; then
    echo "sixos-rebuild: there is no $config/hosts/$host.nix" >&2
    echo "this machine's host name is \"$host\"; $config/hosts has:" >&2
    for f in "$config"/hosts/*.nix; do
      [ -f "$f" ] && echo "  $(basename "$f" .nix)" >&2
    done
    echo "pick one with --host NAME, or add the file; after switching to a host" >&2
    die "the machine takes its name at the next boot, and plain \`sixos-rebuild $action\` finds it"
  fi

  if [ -n "$update" ]; then
    [ -d "$config/.git" ] || die "--update: $config is not a git clone"
    # Pull as whoever owns the clone.  /etc/sixos belongs to you (the
    # sixos-config-owner target in mixins/base), so this is you and your own
    # SSH key is used; the doas fallback is for a clone that is still root's
    # -- one on a machine that hasn't booted this configuration yet.
    if [ -w "$config" ]; then as_owner=(); else as_owner=(doas); fi
    old=$(${git} -C "$config" rev-parse HEAD)
    echo "pulling the newest commits into $config"
    "''${as_owner[@]}" ${git} -C "$config" pull --ff-only \
      || die "git pull failed (above); $config is unchanged.  If you made commits here, merge them yourself: cd $config && git pull"
    new=$(${git} -C "$config" rev-parse HEAD)
    if [ "$old" = "$new" ]; then
      echo "already up to date ($(${git} -C "$config" log -1 --format='%h %s'))"
    else
      ${git} -C "$config" --no-pager log --oneline "$old..$new"
      echo "(to go back: ''${as_owner[*]:+''${as_owner[*]} }git -C $config reset --hard $old)"
    fi
  fi

  echo "building hosts.$host.configuration from $config"
  # no ./result link: it would be left behind in the git clone it builds
  # from (/etc/sixos, or whatever --config names).  The boot and system
  # profiles keep the result from being garbage collected.
  system=$(nix-build "$config" -A "hosts.$host.configuration" --no-out-link)
  echo "$system"
  if [ -n "$step" ]; then
    exec doas "$system/bin/$step"
  fi
''
