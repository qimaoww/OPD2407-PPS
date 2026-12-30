#!/system/bin/sh
# OPD2407-PPS: Runtime status, apply/disable/boost/dry_run/autoboot & log commands
[ -n "${_OPD_LIB_RUNTIME_LOADED:-}" ] && return 0
_OPD_LIB_RUNTIME_LOADED=1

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
  BOOST_PARAM=0
  BOOST_ACTIVE=0
  LED_FILTER_OK=0
  if is_loaded; then
    LOADED=1
    ACTIVE_W="$(read_node "/sys/module/${MODULE_NAME}/parameters/pps_max_w")"
    BOOST_PARAM="$(read_node "/sys/module/${MODULE_NAME}/parameters/boost")"
    BOOST_ACTIVE="$(read_node "/sys/module/${MODULE_NAME}/parameters/boost_active")"
    LED_FILTER_OK="$(read_node "/sys/module/${MODULE_NAME}/parameters/led_filter_ok")"
  fi

  FUSE_TRIPPED=0
  FUSE_REASON=""
  if [ -f "$TRIPPED_FILE" ]; then
    FUSE_TRIPPED=1
    FUSE_REASON="$(head -n 1 "$TRIPPED_FILE" 2>/dev/null | tr -d '\r')"
  fi

  RUN_MODE="$(get_run_mode)"
  MOD_ACTIVE=0
  MOD_VERSION=""
  if ksu_module_active; then
    MOD_ACTIVE=1
  fi
  if [ -r "$KSU_MOD_DIR/module.prop" ]; then
    MOD_VERSION="$(sed -n 's/^version=//p' "$KSU_MOD_DIR/module.prop" 2>/dev/null | head -n 1 | tr -d '\r')"
  fi
  COOLDOWN_VAL=""
  COOLDOWN_VOTER=""
  if [ -r /proc/oplus-votable/COOL_DOWN/status ]; then
    CD_LINE="$(grep 'effective=' /proc/oplus-votable/COOL_DOWN/status 2>/dev/null | head -n 1 | tr -d '\r')"
    COOLDOWN_VOTER="$(printf '%s\n' "$CD_LINE" | sed -n 's/.*effective=\([^ ]*\).*/\1/p')"
    COOLDOWN_VAL="$(printf '%s\n' "$CD_LINE" | sed -n 's/.*v=\([-0-9]*\).*/\1/p')"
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
  printf 'run_mode=%s\n' "$RUN_MODE"
  printf 'mod_active=%s\n' "$MOD_ACTIVE"
  printf 'mod_version=%s\n' "$MOD_VERSION"
  printf 'cooldown_voter=%s\n' "$COOLDOWN_VOTER"
  printf 'cooldown_val=%s\n' "$COOLDOWN_VAL"
  printf 'ko_supported=%s\n' "$KO_OK"
  printf 'loaded=%s\n' "$LOADED"
  printf 'active_w=%s\n' "$ACTIVE_W"
  printf 'config_w=%s\n' "$PPS_MAX_W"
  printf 'auto_start=%s\n' "$AUTO_START"
  printf 'boost=%s\n' "$BOOST"
  printf 'boost_param=%s\n' "${BOOST_PARAM:-0}"
  printf 'boost_active=%s\n' "${BOOST_ACTIVE:-0}"
  printf 'led_filter_ok=%s\n' "${LED_FILTER_OK:-0}"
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
        echo "功率参数无效 ($TARGET_W)" >&2
        exit 2
        ;;
    esac
    if [ "$TARGET_W" -lt 18 ] || [ "$TARGET_W" -gt 55 ]; then
      echo "功率必须在 18~55W 之间" >&2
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
    echo "当前内核 ($KVER) 无匹配 .ko" >&2
    exit 3
  elif [ "$vrc" -eq 2 ]; then
    echo ".ko 文件 SHA-256 校验失败，已中止加载" >&2
    exit 5
  fi

  set_cooldown_force 0

  if is_loaded; then
    if ! rmmod "$MODULE_NAME" 2>&1; then
      echo "卸载旧模块失败" >&2
      exit 4
    fi
  fi

  if insmod "$KO_FILE" dry_run=0 pps_max_w="$PPS_MAX_W" boost="$BOOST" 2>&1; then
    log "APPLY OK: pps_max_w=${PPS_MAX_W} boost=${BOOST}"
    if [ "$BOOST" = "1" ]; then
      echo "已生效 ${PPS_MAX_W}W（充电加速已开）"
    else
      echo "已生效 ${PPS_MAX_W}W"
    fi
    exit 0
  else
    rc=$?
    log "APPLY ERR: rc=${rc} pps_max_w=${PPS_MAX_W} boost=${BOOST}"
    echo "加载失败 (rc=${rc})，如正在快充中请先拔掉快充线再试" >&2
    exit "$rc"
  fi
}

cmd_disable() {
  set_cooldown_force 0
  if is_loaded; then
    if rmmod "$MODULE_NAME" 2>&1; then
      log "DISABLE OK: stock CPA restored"
      echo "已还原原厂协议表与温控"
      exit 0
    else
      echo "卸载失败" >&2
      exit 1
    fi
  else
    echo "当前已为原厂状态"
    exit 0
  fi
}

cmd_set_boost() {
  VAL="$1"
  case "$VAL" in
    0|1) ;;
    *)
      echo "无效开关值：$VAL" >&2
      exit 2
      ;;
  esac
  load_cfg
  BOOST="$VAL"
  save_cfg

  if ! is_loaded; then
    log "BOOST=${VAL} saved (module not loaded yet)"
    if [ "$VAL" = "1" ]; then
      echo "已开启充电加速（点击应用后生效）"
    else
      echo "已关闭充电加速"
    fi
    exit 0
  fi

  if [ -w "/sys/module/${MODULE_NAME}/parameters/boost" ]; then
    echo "$VAL" > "/sys/module/${MODULE_NAME}/parameters/boost" 2>/dev/null || true
  fi

  PPS_ING="$(read_node /sys/class/oplus_chg/battery/ppschg_ing)"
  FAST_CHG="$(read_node /sys/class/oplus_chg/battery/fast_charge)"
  if [ "${PPS_ING:-0}" = "0" ] && [ "${FAST_CHG:-0}" = "0" ]; then
    set_cooldown_force 0
    KVER="$(uname -r)"
    KO_FILE="$MODDIR/ko/${KVER}/${MODULE_NAME}.ko"
    if verify_ko_hash "$KVER" "$KO_FILE" && rmmod "$MODULE_NAME" 2>/dev/null; then
      if insmod "$KO_FILE" dry_run=0 pps_max_w="$PPS_MAX_W" boost="$BOOST" 2>/dev/null; then
        log "BOOST=${VAL} applied cleanly via reload"
        if [ "$VAL" = "1" ]; then
          echo "已开启充电加速（COOL_DOWN=0 + 亮屏不降流）"
        else
          echo "已关闭充电加速（恢复原厂温控与亮屏策略）"
        fi
        exit 0
      fi
    fi
  fi

  set_cooldown_force "$VAL"
  log "BOOST=${VAL} applied live while charging"
  if [ "$VAL" = "1" ]; then
    echo "已开启充电加速（实时生效）"
  else
    echo "已关闭充电加速（实时恢复原厂）"
  fi
}

cmd_dry_run() {
  KVER="$(uname -r)"
  KO_FILE="$MODDIR/ko/${KVER}/${MODULE_NAME}.ko"
  if ! verify_ko_hash "$KVER" "$KO_FILE"; then
    echo "当前内核 ($KVER) 无匹配 .ko 或校验失败" >&2
    exit 3
  fi
  if is_loaded; then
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
    if ksu_module_active; then
      remove_service_hook
      log "AUTOBOOT ON (ksu_linked + 4-layer fuse)"
      echo "已开启开机自启（KSU 模块联动 + 熔断保护）"
    elif install_service_hook; then
      log "AUTOBOOT ON (standalone service.d + 4-layer fuse)"
      echo "已开启开机自启（service.d + 熔断保护）"
    else
      log "AUTOBOOT ON (standalone receiver + 4-layer fuse)"
      echo "已开启开机自启（广播触发 + 熔断保护）"
    fi
  else
    remove_service_hook
    rm -f "$PENDING_FILE" 2>/dev/null || true
    log "AUTOBOOT OFF"
    echo "已关闭开机自启"
  fi
}

cmd_logs() {
  echo "=== 内核日志 ==="
  dmesg | grep -E "opd2407_pps_cpa:|OPLUS_CHG\[(CPA|PPS)\]" | tail -n 30
  if [ -f "$LOG" ]; then
    echo ""
    echo "=== 运行记录 ==="
    tail -n 20 "$LOG"
  fi
}
