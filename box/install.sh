#!/bin/zsh
# Puts our program into the box (GL-RMQ1 with the official firmware 1.8.7). Run again after a change in src/.     install.sh          the program
# First `ZIG=... zsh src/build.sh` when a .c file changed. The password is never needed: the box knows this Mac's ssh key.      install.sh off      and switch the maker's web back end off
set -e; cd "${0:A:h}"; export COPYFILE_DISABLE=1                                                                              # install.sh maker    and bring the maker's back end back
tar -C build -cf - $(cd build; ls) -C ../src $(cd src; ls *.py usb.sh S50kvm) | ./ssh 'mkdir -p /userdata/kvm /etc/kvmd/user/scripts && tar -C /userdata/kvm -xf - && cd /userdata/kvm && chown -R root:root . && mv S50kvm /etc/kvmd/user/scripts/ && chmod 755 /etc/kvmd/user/scripts/S50kvm usb.sh && rm -rf __pycache__'
./ssh sh -s "${1:-}" <<'EOS'
# what the maker put on top; the screen on the box, Wi-Fi (repeater), USB (S50kvmd-otg), the video chip and ssh stay
MAKER="S80ttyd S97kvmd-rndis S98kvmd S98kvmd-media S99gl-pion S99gl_kvm_monitor S99kvmd-janus S99kvmd-nginx S99test_cold_boot"; mkdir -p /etc/init.d/off; cd /etc/init.d
case "$1" in
off) for s in $MAKER; do [ -f $s ] && { ./$s stop; mv $s off/; }; done ;;
maker) for s in $MAKER; do [ -f off/$s ] && { mv off/$s .; ./$s start; }; done ;;
esac
# memory: 336 MB for the system, 176 MB for the chip that reads text (the maker's split, 416 and 96, is too small for it)
fw_printenv bootargs | grep -q "=mem=336M " || { fw_setenv bootargs "$(fw_printenv -n bootargs | sed 's/mem=416M/mem=336M/')"; echo "RESTART THE BOX"; }
A=/soc/scripts/auto_load_all_drv.sh
grep -q "mem=336M" $A || { cp $A $A.maker; sed -i 's#^\( *\)insmod /soc/ko/ax_cmm.ko cmmpool=anonymous,0,0x5A000000,96M#\1if grep -q "^mem=336M " /proc/cmdline; then insmod /soc/ko/ax_cmm.ko cmmpool=anonymous,0,0x55000000,176M; else insmod /soc/ko/ax_cmm.ko cmmpool=anonymous,0,0x5A000000,96M; fi#' $A; echo "RESTART THE BOX"; }
sync; /etc/kvmd/user/scripts/S50kvm restart; sleep 9; tail -n 2 /tmp/kvm.log
EOS
