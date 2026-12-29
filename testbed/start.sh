#!/bin/sh
Xvfb :99 -screen 0 1600x900x24 >/t/xvfb.log 2>&1 &
sleep 2
stty cols 160 rows 50
cd /t/game && exec ./dfhack >/t/dfhack.log 2>&1
