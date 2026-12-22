#!/system/bin/sh
# OPD2407-PPS KernelSU module boot launcher (non-blocking, 4-layer anti-brick + OnePPS rootless bridge)

MODDIR="${0%/*}"
[ ! -e "$MODDIR/disable" ] && [ ! -e "$MODDIR/remove" ] || exit 0

if [ -x "$MODDIR/bin/onepps_ctld" ] && [ -f "$MODDIR/bin/onepps_bridge.sh" ]; then
  "$MODDIR/bin/onepps_ctld" "$MODDIR/bin/onepps_bridge.sh" >/dev/null 2>&1 &
fi
if [ -f "$MODDIR/ctl.sh" ]; then
  /system/bin/sh "$MODDIR/ctl.sh" boot_run >/dev/null 2>&1 &
fi
if [ -f "$MODDIR/bin/onepps_bridge.sh" ]; then
  (
    i=0
    while [ "$i" -lt 60 ]; do
      [ "$(getprop sys.boot_completed)" = "1" ] && [ -r /proc/oplus-votable/UFCS_DISABLE/status ] && break
      sleep 2
      i=$((i + 1))
    done
    /system/bin/sh "$MODDIR/bin/onepps_bridge.sh" boot_ufcs >/dev/null 2>&1 || true
  ) >/dev/null 2>&1 &
fi
exit 0
