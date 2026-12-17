#!/bin/zsh
# Builds KVMBox.exe on this Mac:  ZIG=/path/to/zig zsh build.sh   (zig comes with `pip install ziglang`)
set -e; cd "${0:A:h}"; export ZIG_GLOBAL_CACHE_DIR=${TMPDIR:-/tmp}/zigcache ZIG_LOCAL_CACHE_DIR=${TMPDIR:-/tmp}/zigcache; mkdir -p build
$ZIG rc app.rc build/app.res; $ZIG c++ -target x86_64-windows-gnu -std=c++17 -Os -s -municode -Wl,--subsystem,windows -Wno-everything -o build/KVMBox.exe kvmbox.cpp build/app.res -lole32 -loleaut32 -luuid -lsetupapi -lshell32 -lcomctl32 -ladvapi32 -luser32
rm -f build/*.pdb(N) build/app.res build/*.lib(N); ls -la build; file build/KVMBox.exe
