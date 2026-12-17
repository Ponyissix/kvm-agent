#!/bin/zsh
# The small disk a new computer finds in the box: the programs for it, nothing secret. Run app/mac/build.sh first when that changed.
set -e; cd "${0:A:h}"; export COPYFILE_DISABLE=1; T=$(mktemp -d)
cat > "$T/README.txt" <<'TXT'
Mac：双击 KVMBox，点「同意并安装」。
Windows：双击 KVMBox.exe。
Linux：在终端运行 python3 kvmbox.py（在这个盘的文件夹里）。
TXT
cp -R ../app/mac/build/KVMBox.app "$T/"; for f in ../app/windows/build/KVMBox.exe ../app/linux/kvmbox.py; do [ -f $f ] && cp $f "$T/" || true; done
find "$T" -name "._*" -delete
D=$(mktemp -d); hdiutil create -size 8m -fs "MS-DOS FAT16" -layout NONE -volname KVM $D/a.dmg >/dev/null 2>&1; hdiutil attach -nobrowse -mountpoint $D/m $D/a.dmg >/dev/null 2>&1
cp -RX "$T"/* $D/m/; mkdir -p $D/m/.fseventsd; touch $D/m/.fseventsd/no_log $D/m/.metadata_never_index; find $D/m -name "._*" -delete; sync; hdiutil detach $D/m >/dev/null 2>&1
hdiutil convert $D/a.dmg -format UDTO -o $D/b >/dev/null 2>&1; cp $D/b.cdr build/disk.img; rm -rf "$T" $D; ls -la build/disk.img; file build/disk.img | cut -c1-200
