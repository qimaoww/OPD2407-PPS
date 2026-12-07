#!/system/bin/sh
# OPD2407-PPS KernelSU module installer (zero-flash runtime LKM + WebUI)

SUPPORTED_KVER="6.1.157-android14-11-o-ga55e23467c6c"

ui_print "============================================"
ui_print "  OPD2407-PPS (零刷分区运行时 PPS 模块)"
ui_print "============================================"

MODEL="$(getprop ro.product.model)"
ODM_MODEL="$(getprop ro.product.odm.model)"
DEVICE="$(getprop ro.product.device)"
BOARD="$(getprop ro.product.board)"
KVER="$(uname -r)"

ui_print "- 检测到机型: model=${MODEL:-unknown} device=${DEVICE:-unknown} board=${BOARD:-unknown}"
ui_print "- 检测到内核: ${KVER}"

case "${MODEL}:${ODM_MODEL}:${DEVICE}:${BOARD}" in
  *OPD2407*|*OP615AL1*|*k6897v1_64*)
    ;;
  *)
    abort "! 机型不匹配：本模块仅适用于一加平板 OPD2407 (MT6897)，已中止安装。"
    ;;
esac

KO_FILE="$MODPATH/ko/${KVER}/opd2407_pps_cpa.ko"
if [ ! -f "$KO_FILE" ]; then
  ui_print "! 当前内核版本不受此预编译包支持："
  ui_print "  当前内核: ${KVER}"
  ui_print "  支持内核: ${SUPPORTED_KVER}"
  abort "! 为保证安全已中止安装。OTA 升级后请根据仓库 README 重新编译适配该内核的 .ko。"
fi

# Preserve user config if upgrading an existing install
OLD_CFG="/data/adb/modules/opd2407_pps/config.sh"
if [ -f "$OLD_CFG" ]; then
  cp -f "$OLD_CFG" "$MODPATH/config.sh"
  ui_print "- 已保留原有 config.sh 配置"
fi

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm "$MODPATH/ctl.sh" 0 0 0755

ui_print "- 安装完成（本模块不刷写 dtbo/lk 等任何分区）"
ui_print "- 重启后自动加载，可在 KernelSU 管理器打开 WebUI 控制面板"
ui_print "- 卸载或关闭模块并重启即可 100% 恢复原厂状态"
