#!/bin/zsh
# the reader for the box (ARM, glibc 2.25); compiler: pip install ziglang, its python in $ZIG
cd "$(dirname "$0")" && ${ZIG:-python3} -m ziglang cc -target arm-linux-gnueabihf.2.25 -mcpu=cortex_a7+neon -O3 -ffast-math -s -Wall -shared -fPIC -o ../build/libeye.so -Iax eye.c eye_ax.c pic.c icon.c -lm -ldl
