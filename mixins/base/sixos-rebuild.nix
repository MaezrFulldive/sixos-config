# `sixos-rebuild switch` and friends: build this machine's configuration
# (hosts/<host>.nix in /etc/sixos, a clone of sixos-config) and switch to it
# (docs/configuring.md).
#
# After a switch it re-runs the oneshots the new configuration marks with
# `etc/redo-on-switch/<name>` (see the loop at the end).  s6-rc-update, which
# `activate` runs, never re-runs a oneshot that is already up -- not even one
# whose script changed -- so without this, work a oneshot does *outside* the
# store (the dotfiles links, the links in /etc) silently waited for the next
# boot: adding dotfiles/zsh to this repository put the files in the
# generation and left ~/.config/zsh missing until a reboot.
{ pkgs, desktop-pkgs, ... }:

let
  git = "${desktop-pkgs.git}/bin/git";
  # the system's own s6-rc, the one that matches the live database
  s6-rc = "${pkgs.s6-rc}/bin/s6-rc";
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
  `doas s6-svc -r /run/service/NAME`, or reboot.  The oneshots that put
  files outside the store -- the dotfiles links, the links in /etc -- are the
  exception: `switch` and `test` re-run those (etc/redo-on-switch).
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
  if [ -z "$step" ]; then
    exit 0
  fi

  # The oneshots that have to run again.  A oneshot that only puts something
  # in the store is done once and for all, but one that makes a link in /etc
  # or in a home directory has to run whenever what it links changes -- and
  # s6-rc-update leaves an already-up oneshot alone, so nothing else would
  # run it before the next boot.  A mixin opts in by adding
  # `extra-configuration-links."etc/redo-on-switch/<target>"`, and only for a
  # oneshot that is safe to repeat and that nothing else depends on: `s6-rc
  # -d change` stops a service's dependents too, and they are not started
  # again here.
  redo=""
  case "$step" in
    deploy|activate)
      for f in "$system"/etc/redo-on-switch/*; do
        [ -e "$f" ] || continue          # no markers: the glob stays literal
        redo="$redo ''${f##*/}"
      done
      [ -z "$redo" ] || echo "will re-run:$redo"
      ;;
  esac

  # One doas for the step and the oneshots together: doas is configured
  # without `persist` (mixins/base: `permit :wheel`), so every call of its
  # own would ask for the password again.  The shell is named by its store
  # path because doas replaces $PATH with one whose directories don't exist
  # here.
  doas ${desktop-pkgs.runtimeShell} -c '
    set -e
    "$1/bin/$2"
    if [ -n "$3" ]; then
      # one `change` for the lot: s6-rc works out the order.  A failure is
      # reported, not fatal -- the new system is activated by then, and
      # `deploy` has already made it the one that boots.
      ${s6-rc} -d change $3 && ${s6-rc} -u change $3 \
        || echo "sixos-rebuild: could not re-run$3; try: doas s6-rc -u change$3" >&2
    fi
  ' sixos-rebuild "$system" "$step" "$redo"
''
