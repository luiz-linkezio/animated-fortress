#!/bin/bash
# copy the mod where a Workshop-less install lives, inside the test HOME
D="$HOME/.cache/df-anim-test/home/.local/share/Bay 12 Games/Dwarf Fortress/mods/animated_fortress"
rm -rf "$D"; mkdir -p "$D"; cp -r "$(dirname "$(realpath "$0")")/../mod/info.txt" "$(dirname "$(realpath "$0")")/../mod/scripts_modinstalled" "$D/"
