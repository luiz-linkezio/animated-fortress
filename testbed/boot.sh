#!/bin/bash
# boot the isolated copy and open the fortress in save slot $1 (1=active region6, 2=autosave)
T=$HOME/.cache/df-anim-test
docker rm -f dfanim >/dev/null 2>&1
docker run -dt --name dfanim --network none --security-opt seccomp=unconfined --user $(id -u):$(id -g) -e HOME=/t/home -e DISPLAY=:99 -e SDL_AUDIODRIVER=dummy -e LIBGL_ALWAYS_SOFTWARE=1 -e TERM=xterm -v $T:/t df-anim-test /t/start.sh >/dev/null
sleep 40
docker exec dfanim /t/click.sh 793 488; sleep 4; docker exec dfanim /t/click.sh 700 488; sleep 4
docker exec dfanim /t/click.sh 700 $([ "$1" = 1 ] && echo 488 || echo 527); sleep 90
docker ps -a --filter name=dfanim --format '{{.Status}}'
docker exec dfanim import -window root /t/shot.png
