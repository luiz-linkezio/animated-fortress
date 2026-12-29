#!/bin/bash
# Isolated copy of the game + DFHack inside a container with a virtual screen. The real install is only read.
set -e
T=$HOME/.cache/df-anim-test; here=$(dirname "$(realpath "$0")")
GAME=${1:-$HOME/.local/share/Steam/steamapps/common/Dwarf Fortress}
VER=53.18-r1
mkdir -p "$T/dl" "$T/home"
[ -d "$T/game" ] || cp -a "$GAME" "$T/game"
(cd "$T/dl" && gh release download $VER -R DFHack/dfhack -p "dfhack-$VER-Linux-64bit.tar.bz2" --skip-existing)
tar -xjf "$T/dl/dfhack-$VER-Linux-64bit.tar.bz2" -C "$T/game"
sed -i 's/\[SOUND:YES\]/[SOUND:NO]/; s/\[WINDOWED:NO\]/[WINDOWED:YES]/; s/\[WINDOWEDX:1200\]/[WINDOWEDX:1600]/; s/\[WINDOWEDY:800\]/[WINDOWEDY:900]/; s/\[G_FPS_CAP:144\]/[G_FPS_CAP:60]/' "$T/game/prefs/init.txt"
cp "$here/start.sh" "$here/click.sh" "$T/"
docker build -t df-anim-test -f "$here/Dockerfile" "$T/dl"
