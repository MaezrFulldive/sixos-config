# Turns Unicode's emoji-test.txt into instantmenu items, once, at build time
# (./default.nix pins the file; `sixos-emoji` only reads the result).
#
# A line of emoji-test.txt looks like
#
#   1F600 ; fully-qualified  # 😀 E1.0 grinning face
#
# and the item it becomes is
#
#   {value="😀" match="Smileys & Emotion face-smiling"} 😀  grinning face
#
# so that the menu shows the character and its name, a search also matches
# the group it is in ("food", "flag"), and what the menu prints is the
# character alone.  `value=` has to survive instantmenu's markup quoting: a
# backslash or a double quote inside a quoted value is escaped with a
# backslash, and a malformed block would make the whole line literal (the
# menu would then print the item's text instead of the emoji).
#
# Left out:
#
#   every qualification but `fully-qualified` -- the same emoji again,
#   without its variation selector, which some fonts draw as text;
#
#   the skin-tone variants ("waving hand: light skin tone"), six more items
#   for every emoji that takes one, about 2000 lines of the 5000.  Delete
#   the `skin tone` line below to have them.

/^# group:/    { group = substr($0, 10); next }
/^# subgroup:/ { subgroup = substr($0, 13); next }
/^#/           { next }
/^[ \t]*$/     { next }
$0 !~ /; fully-qualified/ { next }
/skin tone/    { next }

{
  hash = index($0, "#")
  if (hash == 0) next
  rest = substr($0, hash + 2)          # "😀 E1.0 grinning face"
  n = split(rest, field, " ")
  if (n < 3) next
  emoji = field[1]                     # the character (or ZWJ sequence)
  name = ""
  for (i = 3; i <= n; i++)             # field[2] is the emoji version, "E1.0"
    name = name (name == "" ? "" : " ") field[i]

  value = quote(emoji)
  printf "{value=\"%s\" match=\"%s %s\"} %s  %s\n",
    value, quote(group), quote(subgroup), emoji, name
}

function quote(s) {
  gsub(/\\/, "\\\\", s)
  gsub(/"/, "\\\"", s)
  return s
}
