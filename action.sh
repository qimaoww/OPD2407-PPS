#!/system/bin/sh
# KernelSU Manager Action button: inspect status or hot-reload via ctl.sh

MODDIR="${0%/*}"
CTL="$MODDIR/ctl.sh"
MODULE_NAME="opd2407_pps_cpa"
PPS_MAX_W=55

if [ -f "$MODDIR/config.sh" ]; then
  # shellcheck disable=SC1090
  . "$MODDIR/config.sh"
fi

echo "=== OPD2407-PPS 运行状态 ==="
sh "$CTL" status | grep -E "^(kver|loaded|active_w|config_w|auto_start|usb_proto|ppschg_ing|ppschg_power)="

if ! grep -q "^${MODULE_NAME} " /proc/modules 2>/dev/null; then
  echo ""
  echo "模块当前未加载，尝试按配置 (${PPS_MAX_W}W) 加载..."
  sh "$CTL" apply "$PPS_MAX_W"
else
  CUR_W="$(cat /sys/module/${MODULE_NAME}/parameters/pps_max_w 2>/dev/null)"
  if [ -n "$CUR_W" ] && [ "$CUR_W" != "$PPS_MAX_W" ]; then
    echo ""
    echo "检测到配置改为 ${PPS_MAX_W}W，正在热重载..."
    sh "$CTL" apply "$PPS_MAX_W"
  fi
fi

echo ""
sh "$CTL" logs | tail -n 12
