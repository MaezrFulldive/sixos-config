# Overlays over the whole site: all hosts at once (docs/multiple-machines.md).
# Usually a mixin is simpler; this is for things that need to see every
# host, e.g. each machine's address in the others' /etc/hosts:
#
#   { infuse, ... }: [
#     (site-final: site-prev: infuse site-prev {
#       hosts.__values.etc.hosts."192.168.1.10".__assign = [ "nas" ];
#     })
#   ]
{ ... }: [ ]
