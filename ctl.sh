#!/system/bin/sh
# OPD2407-PPS unified control backend for WebUI, action.sh, and service.sh
# Strict input validation; never touches any flash partition.

MODDIR="${0%/*}"
CFG="$MODDIR/config.sh"
LOG="$MODDIR/runtime.log"
MODULE_NAME="opd2407_pps_cpa"

PPS_MAX_W=55
AUTO_START=1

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
  # Extract active [TOKEN] from usb_type string
  printf '%s\n' "$1" | sed -n 's/.*\[\([^]]*\)\].*/\1/p'
}

cmd_status() {
  load_cfg
  KVER="$(uname -r)"
  KO_FILE="$MODDIR/ko/${KVER}/${MODULE_NAME}.ko"
  KO_OK=0
  [ -f "$KO_FILE" ] && KO_OK=1

  LOADED=0
  ACTIVE_W=""
  if is_loaded; then
    LOADED=1
    ACTIVE_W="$(read_node "/sys/module/${MODULE_NAME}/parameters/pps_max_w")"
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
  if [ ! -f "$KO_FILE" ]; then
    echo "错误：当前内核 ($KVER) 无适配的 .ko，未做任何修改" >&2
    exit 3
  fi

  if is_loaded; then
    if ! rmmod "$MODULE_NAME" 2>&1; then
      echo "错误：卸载旧模块失败" >&2
      exit 4
    fi
  fi

  if insmod "$KO_FILE" dry_run=0 pps_max_w="$PPS_MAX_W" 2>&1; then
    echo "$(date '+%Y-%m-%d %H:%M:%S') APPLY OK: pps_max_w=${PPS_MAX_W}" >> "$LOG"
    echo "已生效：PPS 上限 ${PPS_MAX_W}W"
    exit 0
  else
    rc=$?
    echo "$(date '+%Y-%m-%d %H:%M:%S') APPLY ERR: rc=${rc} pps_max_w=${PPS_MAX_W}" >> "$LOG"
    echo "加载失败 (rc=${rc})：如正在快充中请先拔掉快充线再试" >&2
    exit "$rc"
  fi
}

cmd_disable() {
  if is_loaded; then
    if rmmod "$MODULE_NAME" 2>&1; then
      echo "$(date '+%Y-%m-%d %H:%M:%S') DISABLE OK: stock CPA restored" >> "$LOG"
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
  if [ ! -f "$KO_FILE" ]; then
    echo "当前内核 ($KVER) 无适配的 .ko" >&2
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
    echo "已开启开机自动加载"
  else
    echo "已关闭开机自动加载"
  fi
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
  logs)         cmd_logs ;;
  *)
    echo "Usage: $0 {status|apply [18..55]|disable|dry_run|set_autoboot <0|1>|logs}" >&2
    exit 1
    ;;
esac
