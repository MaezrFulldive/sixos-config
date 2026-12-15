# earlyoom: when memory runs out, kill the biggest program before the machine
# freezes. Also the example of how to write a service. Turn it on inline in a
# host file:
#   ({ host, ... }: { targets.earlyoom.__assign = host.services.earlyoom { }; })

# given by sixos
{ pkgs
, six
, targets

# given by you: host.services.earlyoom { min-free-percent = 10; }
, package ? pkgs.earlyoom
, min-free-percent ? 5   # act when both free RAM and free swap drop below this
, extra-args ? [ ]
}:

# A program that keeps running. s6 restarts it if it dies and writes its
# output to /var/log/earlyoom/current. It must stay in the foreground.
six.mkFunnel {
  run.argv = [
    "${package}/bin/earlyoom"
    "-m" (toString min-free-percent)
    "-s" (toString min-free-percent)
  ] ++ extra-args;

  # it reads /proc/meminfo
  passthru.after = [ targets.mounts.proc ];
}
