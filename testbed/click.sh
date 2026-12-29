#!/bin/sh
# usage: click.sh X Y
xdotool mousemove $1 $2; sleep 0.4; xdotool mousedown 1; sleep 0.2; xdotool mouseup 1
