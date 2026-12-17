#!/system/bin/sh
# OPD2407-PPS unified control backend for KSU WebUI, action.sh, and service.sh
# Zero partition flashing; 4-layer anti-brick boot protection + SHA-256 verification.

MODDIR="${0%/*}"
CFG="$MODDIR/config.sh"
LOG="$MODDIR/runtime.log"
SHA_FILE="$MODDIR/ko.sha256"
PENDING_FILE="$MODDIR/boot_pending"
TRIPPED_FILE="$MODDIR/boot_tripped"
BOOT_LOCK="/dev/.opd2407_pps_ksu_boot.lock"
MODULE_NAME="opd2407_pps_cpa"

BOOT_SETTLE_SEC=15
WATCH_WINDOW_SEC=20

PPS_MAX_W=55
AUTO_START=1

log() {
  echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"
}

load_cfg() {
  PPS_MAX_W=55
  AUTO_START=1
  if [ -f "$CFG" ]; then
    # shellcheck disable=SC1090
    . "$CFG"
  fi
  case "$PPS_MAX_W" in
    ''|*[!0-9]*) PPS_MAX_W=55 ;;
  esac
  if [ "$PPS_MAX_W" -lt 18 ] || [ "$PPS_MAX_W" -gt 55 ]; then
    PPS_MAX_W=55
  fi
  case "$AUTO_START" in
    0|1) ;;
    *) AUTO_START=1 ;;
  esac
}

save_cfg() {
  cat > "$CFG" <<EOF
# OPD2407-PPS 运行时配置（可在 KernelSU WebUI 中修改）
# PPS_MAX_W: 18 ~ 55（单位：W），默认 55（对应原厂海外 PPS 55W 配置）
# AUTO_START: 1=开机自动加载，0=开机不加载
PPS_MAX_W=${PPS_MAX_W}
AUTO_START=${AUTO_START}
EOF
}

is_loaded() {
  grep -q "^${MODULE_NAME} " /proc/modules 2>/dev/null
}

read_node() {
  if [ -r "$1" ]; then
    cat "$1" 2>/dev/null | head -n 1 | tr -d '\r'
  fi
}

extract_bracket() {
  printf '%s\n' "$1" | sed -n 's/.*\[\([^]]*\)\].*/\1/p'
}

verify_ko_hash() {
  KVER="$1"
  KO_FILE="$2"
  [ -f "$KO_FILE" ] || return 1
  [ -f "$SHA_FILE" ] || return 0
  EXPECTED="$(awk -v k="$KVER" '$2 == k {print tolower($1); exit}' "$SHA_FILE" 2>/dev/null)"
  [ -n "$EXPECTED" ] || return 0
  if command -v sha256sum >/dev/null 2>&1; then
    ACTUAL="$(sha256sum "$KO_FILE" 2>/dev/null | awk '{print tolower($1)}')"
    [ "$ACTUAL" = "$EXPECTED" ] || return 2
  fi
  return 0
}

cmd_status() {
  load_cfg
  KVER="$(uname -r)"
  KO_FILE="$MODDIR/ko/${KVER}/${MODULE_NAME}.ko"
  KO_OK=0
  if verify_ko_hash "$KVER" "$KO_FILE"; then
    KO_OK=1
  fi

  LOADED=0
  ACTIVE_W=""
  if is_loaded; then
    LOADED=1
    ACTIVE_W="$(read_node "/sys/module/${MODULE_NAME}/parameters/pps_max_w")"
  fi

  FUSE_TRIPPED=0
  FUSE_REASON=""
  if [ -f "$TRIPPED_FILE" ]; then
    FUSE_TRIPPED=1
    FUSE_REASON="$(head -n 1 "$TRIPPED_FILE" 2>/dev/null | tr -d '\r')"
  fi

  MODEL="$(getprop ro.product.model)"
  DEVICE="$(getprop ro.product.device)"
  BUILD_VER="$(getprop ro.build.display.id)"
  SOC="$(read_node /sys/class/power_supply/battery/capacity)"
  TEMP_X10="$(read_node /sys/class/power_supply/battery/temp)"
  BATT_V="$(read_node /sys/class/power_supply/battery/voltage_now)"
  BATT_I="$(read_node /sys/class/power_supply/battery/current_now)"
  USB_V="$(read_node /sys/class/power_supply/usb/voltage_now)"
  USB_I="$(read_node /sys/class/power_supply/usb/current_now)"
  USB_TYPE_RAW="$(read_node /sys/class/power_supply/usb/usb_type)"
  USB_PROTO="$(extract_bracket "$USB_TYPE_RAW")"
  [ -z "$USB_PROTO" ] && USB_PROTO="$(read_node /sys/class/power_supply/usb/type)"
  PPS_ING="$(read_node /sys/class/oplus_chg/battery/ppschg_ing)"
  PPS_PWR="$(read_node /sys/class/oplus_chg/battery/ppschg_power)"
  FAST_CHG="$(read_node /sys/class/oplus_chg/battery/fast_charge)"
  SOH="$(read_node /sys/class/oplus_chg/battery/battery_soh)"

  printf 'model=%s\n' "$MODEL"
  printf 'device=%s\n' "$DEVICE"
  printf 'build=%s\n' "$BUILD_VER"
  printf 'kver=%s\n' "$KVER"
  printf 'ko_supported=%s\n' "$KO_OK"
  printf 'loaded=%s\n' "$LOADED"
  printf 'active_w=%s\n' "$ACTIVE_W"
  printf 'config_w=%s\n' "$PPS_MAX_W"
  printf 'auto_start=%s\n' "$AUTO_START"
  printf 'fuse_tripped=%s\n' "$FUSE_TRIPPED"
  printf 'fuse_reason=%s\n' "$FUSE_REASON"
  printf 'soc=%s\n' "$SOC"
  printf 'temp_x10=%s\n' "$TEMP_X10"
  printf 'batt_v=%s\n' "$BATT_V"
  printf 'batt_i=%s\n' "$BATT_I"
  printf 'usb_v=%s\n' "$USB_V"
  printf 'usb_i=%s\n' "$USB_I"
  printf 'usb_proto=%s\n' "$USB_PROTO"
  printf 'ppschg_ing=%s\n' "$PPS_ING"
  printf 'ppschg_power=%s\n' "$PPS_PWR"
  printf 'fast_charge=%s\n' "$FAST_CHG"
  printf 'soh=%s\n' "$SOH"
}

cmd_apply() {
  TARGET_W="$1"
  load_cfg
  if [ -n "$TARGET_W" ]; then
    case "$TARGET_W" in
      ''|*[!0-9]*)
        echo "错误：功率参数无效 ($TARGET_W)" >&2
        exit 2
        ;;
    esac
    if [ "$TARGET_W" -lt 18 ] || [ "$TARGET_W" -gt 55 ]; then
      echo "错误：功率必须在 18~55W 之间 (当前输入: ${TARGET_W}W)" >&2
      exit 2
    fi
    PPS_MAX_W="$TARGET_W"
    save_cfg
  fi

  KVER="$(uname -r)"
  KO_FILE="$MODDIR/ko/${KVER}/${MODULE_NAME}.ko"
  verify_ko_hash "$KVER" "$KO_FILE"
  vrc=$?
  if [ "$vrc" -eq 1 ]; then
    echo "错误：当前内核 ($KVER) 无适配的 .ko，未做任何修改" >&2
    exit 3
  elif [ "$vrc" -eq 2 ]; then
    echo "错误：.ko 文件 SHA-256 校验失败，已中止加载" >&2
    exit 5
  fi

  if is_loaded; then
    if ! rmmod "$MODULE_NAME" 2>&1; then
      echo "错误：卸载旧模块失败" >&2
      exit 4
    fi
  fi

  if insmod "$KO_FILE" dry_run=0 pps_max_w="$PPS_MAX_W" 2>&1; then
    log "APPLY OK: pps_max_w=${PPS_MAX_W}"
    echo "已生效：PPS 上限 ${PPS_MAX_W}W"
    exit 0
  else
    rc=$?
    log "APPLY ERR: rc=${rc} pps_max_w=${PPS_MAX_W}"
    echo "加载失败 (rc=${rc})：如正在快充中请先拔掉快充线再试" >&2
    exit "$rc"
  fi
}

cmd_disable() {
  if is_loaded; then
    if rmmod "$MODULE_NAME" 2>&1; then
      log "DISABLE OK: stock CPA restored"
      echo "已关闭并还原原厂 CPA 协议表"
      exit 0
    else
      echo "卸载失败" >&2
      exit 1
    fi
  else
    echo "当前已处于原厂未加载状态"
    exit 0
  fi
}

cmd_dry_run() {
  KVER="$(uname -r)"
  KO_FILE="$MODDIR/ko/${KVER}/${MODULE_NAME}.ko"
  if ! verify_ko_hash "$KVER" "$KO_FILE"; then
    echo "当前内核 ($KVER) 无适配的 .ko 或校验失败" >&2
    exit 3
  fi
  if is_loaded; then
    echo "提示：模块当前已处于运行状态，直接输出实时内核记录："
    dmesg | grep "${MODULE_NAME}:" | tail -n 16
    exit 0
  fi
  if insmod "$KO_FILE" dry_run=1 2>&1; then
    dmesg | grep "${MODULE_NAME}:" | tail -n 12
    rmmod "$MODULE_NAME" 2>/dev/null || true
    exit 0
  else
    rc=$?
    echo "dry_run 失败 (rc=${rc})" >&2
    exit "$rc"
  fi
}

cmd_set_autoboot() {
  VAL="$1"
  case "$VAL" in
    0|1) ;;
    *)
      echo "无效开关值：$VAL" >&2
      exit 2
      ;;
  esac
  load_cfg
  AUTO_START="$VAL"
  save_cfg
  if [ "$VAL" = "1" ]; then
    rm -f "$TRIPPED_FILE" "$PENDING_FILE" 2>/dev/null || true
    log "AUTOBOOT ON (4-layer fuse armed)"
    echo "已开启开机自启（熔断保护已就绪）"
  else
    rm -f "$PENDING_FILE" 2>/dev/null || true
    log "AUTOBOOT OFF"
    echo "已关闭开机自启"
  fi
}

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
    sync
    log "FUSE TRIPPED: previous boot did not clear pending sentinel ($PREV); AUTO_START=0"
    exit 0
  fi

  load_cfg
  if [ "$AUTO_START" != "1" ]; then
    log "BOOT SKIP: AUTO_START=0"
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

  # Arm persistent pending sentinel BEFORE insmod and flush to storage
  printf '%s kver=%s w=%s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$KVER" "$PPS_MAX_W" > "$PENDING_FILE"
  sync

  log "BOOT LOAD: insmod $KO_FILE pps_max_w=${PPS_MAX_W}"
  if insmod "$KO_FILE" dry_run=0 pps_max_w="$PPS_MAX_W" >> "$LOG" 2>&1; then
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

cmd_logs() {
  echo "=== 内核模块与 CPA/PPS 日志 ==="
  dmesg | grep -E "opd2407_pps_cpa:|OPLUS_CHG\[(CPA|PPS)\]" | tail -n 40
  if [ -f "$LOG" ]; then
    echo ""
    echo "=== 模块运行记录 (runtime.log) ==="
    tail -n 25 "$LOG"
  fi
}

case "$1" in
  status)       cmd_status ;;
  apply)        cmd_apply "$2" ;;
  disable)      cmd_disable ;;
  dry_run)      cmd_dry_run ;;
  set_autoboot) cmd_set_autoboot "$2" ;;
  boot_run)     cmd_boot_run ;;
  logs)         cmd_logs ;;
  *)
    echo "Usage: $0 {status|apply [18..55]|disable|dry_run|set_autoboot <0|1>|boot_run|logs}" >&2
    exit 1
    ;;
esac
