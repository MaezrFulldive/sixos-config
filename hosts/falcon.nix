# ThinkPad Yoga 260, for drawing.
{ mixins, profiles, ... }:

{
  settings = {
    username = "maezr";
    timezone = "America/Phoenix";

    root-disk-modules = [ "nvme" ];
  };

  mixins = profiles.laptop ++ (with mixins; [
    art            # Krita, GIMP, Blender, Septabee
    (package "discord")
  ]) ++ profiles.personal;   # my files and my defaults, last: taste, not function
}
