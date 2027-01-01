#!/bin/bash
# gadget-up.sh — bring up the NCM root gadget
set -e
[ "$(id -u)" -eq 0 ] || exec sudo bash "$0" "$@"
modprobe dwc2 2>/dev/null || true
modprobe libcomposite 2>/dev/null || true
G=/sys/kernel/config/usb_gadget/g1
mkdir -p $G
cd $G
# idempotent: if g1 is already bound to a UDC, don't rewrite its (busy) attributes — just ensure usb0 is up
if [ -n "$(cat UDC 2>/dev/null)" ]; then
  echo "gadget g1 already bound ($(cat UDC)) — ensuring usb0 is up"
  ip link set usb0 up 2>/dev/null || true
  ip addr add 192.168.42.50/24 dev usb0 2>/dev/null || true
  echo "usb0 = 192.168.42.50/24"; exit 0
fi
[ -d strings/0x409 ] || mkdir -p strings/0x409
echo 0x25e1 > idVendor
echo 0x4d00 > idProduct
echo 0x0100 > bcdUSB
echo 0x0101 > bcdDevice
echo "Raspberry Pi" > strings/0x409/manufacturer
echo "USB Ethernet" > strings/0x409/product
mkdir -p functions/ncm.usb0
mkdir -p configs/b.1/strings/0x409
echo "CDC NCM" > configs/b.1/strings/0x409/configuration
echo 250 > configs/b.1/MaxPower
ln -s functions/ncm.usb0 configs/b.1/ 2>/dev/null || true
UDC=$(ls /sys/class/udc 2>/dev/null | head -1)
[ -n "$UDC" ] || { echo "no UDC in /sys/class/udc — is dwc2 loaded / USB-OTG port in device mode?"; exit 1; }
echo "$UDC" > UDC
ip link set usb0 up 2>/dev/null || true
ip addr add 192.168.42.50/24 dev usb0 2>/dev/null || true
echo "gadget up on $UDC, usb0 = 192.168.42.50/24"
