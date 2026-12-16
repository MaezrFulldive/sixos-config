# Changes to all machines at once, for example:
#   { infuse, ... }: [
#     (site-final: site-prev: infuse site-prev {
#       hosts.__values.etc.hosts."192.168.1.10".__assign = [ "nas" ];
#     })
#   ]
{ ... }: [ ]
