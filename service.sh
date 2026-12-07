#!/system/bin/sh
# OPD2407-PPS boot-time runtime loader (zero-flash, self-verifying)

MODDIR="${0%/*}"
LOG="$MODDIR/runtime.log"
MODULE_NAME="opd2407_pps_cpa"
PPS_MAX_W=55
AUTO_START=1

log() {
  echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"
}

: > "$LOG"
log "service.sh started"

if [ -f "$MODDIR/config.sh" ]; then
  # shellcheck disable=SC1090
  . "$MODDIR/config.sh"
fi

if [ "$AUTO_START" = "0" ]; then
  log "SKIP: AUTO_START=0 in config.sh"
  exit 0
fi

# Wait for boot completion and oplus_chg_v2 + soc:oplus,cpa readiness (max 60s)
i=0
while [ "$i" -lt 60 ]; do
  boot_done="$(getprop sys.boot_completed)"
  chg_state="$(cat /sys/module/oplus_chg_v2/initstate 2>/dev/null)"
  if [ "$boot_done" = "1" ] && [ "$chg_state" = "live" ] && [ -d /sys/bus/platform/devices/soc:oplus,cpa ]; then
    break
  fi
  sleep 1
  i=$((i + 1))
done

# Brief settle window for CPA protocol_ready callbacks
sleep 2

KVER="$(uname -r)"
KO_FILE="$MODDIR/ko/${KVER}/${MODULE_NAME}.ko"

if [ ! -f "$KO_FILE" ]; then
  log "SKIP: kernel '$KVER' not supported (missing $KO_FILE); system untouched"
  exit 0
fi

case "$PPS_MAX_W" in
  ''|*[!0-9]*)
    log "WARN: invalid PPS_MAX_W='$PPS_MAX_W', fallback to 55"
    PPS_MAX_W=55
    ;;
esac

if [ "$PPS_MAX_W" -lt 18 ] || [ "$PPS_MAX_W" -gt 55 ]; then
  log "WARN: PPS_MAX_W=$PPS_MAX_W out of range [18..55], fallback to 55"
  PPS_MAX_W=55
fi

if grep -q "^${MODULE_NAME} " /proc/modules 2>/dev/null; then
  log "INFO: ${MODULE_NAME} already loaded"
  exit 0
fi

log "INFO: loading $KO_FILE (dry_run=0 pps_max_w=${PPS_MAX_W})"
if insmod "$KO_FILE" dry_run=0 pps_max_w="$PPS_MAX_W" >> "$LOG" 2>&1; then
  log "OK: ${MODULE_NAME} loaded successfully (pps_max_w=${PPS_MAX_W})"
  dmesg | grep "${MODULE_NAME}:" | tail -n 10 >> "$LOG" 2>/dev/null
else
  rc=$?
  log "ERR: insmod failed with rc=${rc} (kernel untouched)"
  dmesg | grep "${MODULE_NAME}:" | tail -n 10 >> "$LOG" 2>/dev/null
fi

exit 0
