#!/system/bin/sh
# OPD2407-PPS KernelSU module boot launcher (non-blocking, 4-layer anti-brick)

MODDIR="${0%/*}"
if [ -f "$MODDIR/ctl.sh" ]; then
  /system/bin/sh "$MODDIR/ctl.sh" boot_run >/dev/null 2>&1 &
fi
exit 0
