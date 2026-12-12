# Reads .desktop files (their paths are awk's arguments) and writes one
# tab-separated line per entry, which is what sixos-desktop hands to the
# utilities in ./default.nix:
#
#   1 path   2 name   3 exec   4 terminal (0/1)   5 show (0/1)
#   6 mimetypes (semicolon-separated)   7 StartupWMClass   8 search words
#
# Only the [Desktop Entry] section is read, so a file's [Desktop Action ...]
# sections can't overwrite its Name or Exec, and only the unlocalised keys:
# `Name[de]=` is a different key to awk, which is what we want -- the menu
# shows the C locale's name, like every other launcher here.
#
# `show` is 0 for an entry that asks not to be listed (NoDisplay or Hidden);
# the launcher drops those, and `sixos-desktop exec` still runs them (a
# NoDisplay entry is a real program, it just isn't meant to be browsed).
# Entries that are not Type=Application, or have no Exec, are left out
# entirely: there is nothing to start.

function flush() {
  if (path != "" && type == "Application" && exec != "")
    printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n",
      path, name, exec, terminal, show, mime, wmclass, words
  path = ""; name = ""; exec = ""; terminal = "0"; show = "1"
  mime = ""; wmclass = ""; words = ""; type = ""; in_entry = 0
}

FNR == 1 { flush(); path = FILENAME }

/^[ \t]*#/ { next }

# a section header: everything after it belongs to that section
/^[ \t]*\[/ { in_entry = ($0 ~ /^[ \t]*\[Desktop Entry\]/); next }

!in_entry { next }

{
  eq = index($0, "=")
  if (eq == 0) next
  key = substr($0, 1, eq - 1)
  value = substr($0, eq + 1)
  sub(/[ \t]+$/, "", key)
  sub(/^[ \t]+/, "", value)
  gsub(/\t/, " ", value)        # the output is tab-separated

  if (key == "Type") type = value
  else if (key == "Name" && name == "") name = value
  else if (key == "Exec" && exec == "") exec = value
  else if (key == "MimeType") mime = value
  else if (key == "StartupWMClass") wmclass = value
  else if (key == "Terminal") terminal = (value == "true") ? "1" : "0"
  else if (key == "NoDisplay" || key == "Hidden") { if (value == "true") show = "0" }
  # what a search should find the entry by, besides its name
  else if (key == "Comment" || key == "GenericName" || key == "Keywords")
    words = words (words == "" ? "" : " ") value
}

END { flush() }
