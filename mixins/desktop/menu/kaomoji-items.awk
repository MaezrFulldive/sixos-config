# Turns ./kaomoji.txt (`name<TAB>kaomoji`) into instantmenu items, at build
# time, the same way ./emoji-items.awk turns Unicode's emoji-test.txt into
# them:
#
#   shrug<TAB>¯\_(ツ)_/¯   ->   {value="¯\\_(ツ)_/¯"} ¯\_(ツ)_/¯  shrug
#
# The kaomoji goes in `value=` as well as in the label, so that what the menu
# prints is the kaomoji alone, without its name.  Quoted values are the one
# place instantmenu's markup needs escaping -- a backslash escapes the next
# character there, and ¯\_(ツ)_/¯ is full of backslashes -- so every
# backslash and double quote is doubled here.  A malformed block would make
# the whole line literal, and the menu would print "¯\_(ツ)_/¯  shrug".

/^[ \t]*#/ { next }
/^[ \t]*$/ { next }

{
  tab = index($0, "\t")
  if (tab == 0) next
  name = substr($0, 1, tab - 1)
  kaomoji = substr($0, tab + 1)
  if (name == "" || kaomoji == "") next

  value = kaomoji
  gsub(/\\/, "\\\\", value)
  gsub(/"/, "\\\"", value)
  printf "{value=\"%s\"} %s  %s\n", value, kaomoji, name
}
