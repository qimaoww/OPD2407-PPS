#!/system/bin/sh
# OPD2407-PPS: 4-layer anti-brick boot auto-load state machine
[ -n "${_OPD_LIB_BOOT_FUSE_LOADED:-}" ] && return 0
_OPD_LIB_BOOT_FUSE_LOADED=1

cmd_boot_run() {
  if ! mkdir "$BOOT_LOCK" 2>/dev/null; then
    exit 0
  fi
  trap 'rmdir "$BOOT_LOCK" 2>/dev/null || true' EXIT

  # Layer 1: Safe Mode guard
  if [ "$(getprop persist.sys.safemode)" = "1" ] || [ "$(getprop ro.sys.safemode)" = "1" ]; then
    log "BOOT SKIP: Android safe mode active"
    exit 0
  fi

  # Layer 2: Already fused off
  if [ -f "$TRIPPED_FILE" ]; then
    log "BOOT SKIP: anti-brick fuse already tripped"
    exit 0
  fi

  # Layer 3: Transaction sentinel check BEFORE touching kernel
  if [ -f "$PENDING_FILE" ]; then
    PREV="$(head -n 1 "$PENDING_FILE" 2>/dev/null | tr -d '\r')"
    printf '%s 上次开机加载未通过稳定期 (%s)\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$PREV" > "$TRIPPED_FILE"
    rm -f "$PENDING_FILE"
    load_cfg
    AUTO_START=0
    save_cfg
    remove_service_hook
    sync
    log "FUSE TRIPPED: previous boot did not clear pending sentinel ($PREV); AUTO_START=0"
    exit 0
  fi

  load_cfg
  if [ "$AUTO_START" != "1" ]; then
    exit 0
  fi

  # Layer 4: Wait for desktop boot + oplus_chg_v2 + soc:oplus,cpa readiness
  i=0
  while [ "$i" -lt 90 ]; do
    boot_done="$(getprop sys.boot_completed)"
    chg_state="$(cat /sys/module/oplus_chg_v2/initstate 2>/dev/null)"
    if [ "$boot_done" = "1" ] && [ "$chg_state" = "live" ] && [ -d /sys/bus/platform/devices/soc:oplus,cpa ]; then
      break
    fi
    sleep 1
    i=$((i + 1))
  done

  if [ "$(getprop sys.boot_completed)" != "1" ]; then
    log "BOOT SKIP: sys.boot_completed timeout"
    exit 0
  fi

  sleep "$BOOT_SETTLE_SEC"

  load_cfg
  if [ "$AUTO_START" != "1" ] || [ -f "$TRIPPED_FILE" ]; then
    exit 0
  fi

  if is_loaded; then
    log "BOOT SKIP: ${MODULE_NAME} already loaded"
    exit 0
  fi

  KVER="$(uname -r)"
  KO_FILE="$MODDIR/ko/${KVER}/${MODULE_NAME}.ko"
  verify_ko_hash "$KVER" "$KO_FILE"
  vrc=$?
  if [ "$vrc" -ne 0 ]; then
    log "BOOT SKIP: kernel '$KVER' mismatch or SHA-256 verify failed (rc=$vrc)"
    exit 0
  fi

  printf '%s kver=%s w=%s boost=%s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$KVER" "$PPS_MAX_W" "$BOOST" > "$PENDING_FILE"
  sync

  log "BOOT LOAD: insmod $KO_FILE pps_max_w=${PPS_MAX_W} boost=${BOOST}"
  if insmod "$KO_FILE" dry_run=0 pps_max_w="$PPS_MAX_W" boost="$BOOST" >> "$LOG" 2>&1; then
    log "BOOT OK: loaded, watching ${WATCH_WINDOW_SEC}s before clearing sentinel"
    sleep "$WATCH_WINDOW_SEC"
    rm -f "$PENDING_FILE"
    sync
    log "BOOT VERIFIED: sentinel cleared, system stable"
  else
    rc=$?
    rm -f "$PENDING_FILE"
    sync
    log "BOOT ERR: insmod returned rc=${rc} (kernel untouched)"
  fi
  exit 0
}
