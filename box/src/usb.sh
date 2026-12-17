#!/bin/sh
# What the computer finds on the cable: a keyboard, a mouse, a small read-only disk (only while something is in it) and a direct line to this program.
# No network, no driver and no key is needed for that line.      usb.sh | usb.sh disk FILE | usb.sh disk (takes it out)
C=/sys/kernel/config; G=$C/usb_gadget/kvm; HERE=$(dirname "$0")
if [ "$1" = disk ]; then
	L=$G/functions/mass_storage.0/lun.0; [ -n "$(cat $L/file)" ] && echo 1 > $L/forced_eject; [ -n "$2" ] && echo "$2" > $L/file; exit
fi
[ -d $G ] && exit; mountpoint -q $C || mount -t configfs none $C
O=$C/usb_gadget/rockchip  # the maker's: take it apart
if [ -d $O ]; then
	echo "" > $O/UDC 2>/dev/null; rm -f $O/configs/*/*.* $O/os_desc/b.1 2>/dev/null; rmdir $O/configs/*/strings/* $O/configs/* $O/functions/* $O/strings/* $O 2>/dev/null
fi
set -e; mkdir $G; cd $G; mkdir strings/0x409 configs/c.1 configs/c.1/strings/0x409
echo 0x38eb > idVendor; echo 0x0006 > idProduct; echo 0x0100 > bcdDevice; echo 0x0200 > bcdUSB
echo 0xEF > bDeviceClass; echo 0x02 > bDeviceSubClass; echo 0x01 > bDeviceProtocol  # several things in one: Windows wants it said like this
echo KVM > strings/0x409/manufacturer; echo "KVM Box" > strings/0x409/product; echo KVM0001 > strings/0x409/serialnumber
echo "KVM Box" > configs/c.1/strings/0x409/configuration; echo 500 > configs/c.1/MaxPower
hid() {  # name protocol subclass length descriptor
	mkdir functions/hid.$1; echo $2 > functions/hid.$1/protocol; echo $3 > functions/hid.$1/subclass; echo $4 > functions/hid.$1/report_length; echo "$5" | xxd -r -p > functions/hid.$1/report_desc; ln -s functions/hid.$1 configs/c.1/
}
hid usb0 1 1 8 05010906a101050719e029e71500250175019508810295017508810195057501050819012905910295017503910195067508150026ff00050719002aff008100c0
hid usb1 0 0 7 05010902a1010901a1000509190129081500250195087501810205010930093116000026ff7f75109502810209381581257f750895018106050c0a38021581257f750895018106c0c0
mkdir functions/acm.usb0; ln -s functions/acm.usb0 configs/c.1/
mkdir functions/mass_storage.0; L=functions/mass_storage.0/lun.0; echo 1 > $L/removable; echo 1 > $L/ro; echo "KVM     Box             1.00" > $L/inquiry_string; ln -s functions/mass_storage.0 configs/c.1/
ls /sys/class/udc | head -1 > UDC
