#!/system/bin/sh
# KernelSU Manager Action button: inspect status or reload with config.sh

MODDIR="${0%/*}"
MODULE_NAME="opd2407_pps_cpa"
KVER="$(uname -r)"
KO_FILE="$MODDIR/ko/${KVER}/${MODULE_NAME}.ko"
PPS_MAX_W=55

if [ -f "$MODDIR/config.sh" ]; then
  # shellcheck disable=SC1090
  . "$MODDIR/config.sh"
fi

echo "=== OPD2407-PPS 运行状态 ==="
echo "内核版本: $KVER"
echo "配置功率: ${PPS_MAX_W}W (可在 config.sh 修改 18..55)"

if [ ! -f "$KO_FILE" ]; then
  echo "状态: 当前内核无匹配 .ko，未加载（安全跳过）"
  exit 0
fi

if grep -q "^${MODULE_NAME} " /proc/modules 2>/dev/null; then
  CUR_W="$(cat /sys/module/${MODULE_NAME}/parameters/pps_max_w 2>/dev/null)"
  echo "状态: 已加载 (当前生效上限: ${CUR_W:-unknown}W)"
  if [ -n "$CUR_W" ] && [ "$CUR_W" != "$PPS_MAX_W" ]; then
    echo "检测到 config.sh 已改为 ${PPS_MAX_W}W，正在热重载模块..."
    if rmmod "$MODULE_NAME" 2>&1 && insmod "$KO_FILE" dry_run=0 pps_max_w="$PPS_MAX_W" 2>&1; then
      echo "热重载成功: 当前生效上限 ${PPS_MAX_W}W"
    else
      echo "热重载失败（请先拔掉快充线再重试）"
    fi
  fi
else
  echo "状态: 未加载，尝试立即加载 (${PPS_MAX_W}W)..."
  if insmod "$KO_FILE" dry_run=0 pps_max_w="$PPS_MAX_W" 2>&1; then
    echo "加载成功 (${PPS_MAX_W}W)"
  else
    echo "加载失败，请检查内核日志"
  fi
fi

echo ""
echo "=== 最近内核日志 ==="
dmesg | grep "${MODULE_NAME}:" | tail -n 10
