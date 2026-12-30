#!/system/bin/sh
# OnePPS rootless KSU module bridge facade for OPD2407-PPS.
# Invoked exclusively by bin/onepps_ctld (SO_PEERCRED + command allowlist verified).

BINDIR="${0%/*}"
MODDIR="${BINDIR%/bin}"
CTL="$MODDIR/ctl.sh"

# shellcheck disable=SC1091
. "$MODDIR/lib/common.sh"
# shellcheck disable=SC1091
. "$MODDIR/lib/ufcs.sh"

ACTION="${1:-}"
ARG1="${2:-}"
ARG2="${3:-}"

case "$ACTION" in
  status)
    kv adapter opd2407
    kv device_name "一加平板 · OPD2407"
    kv cap_pps 1
    kv cap_power_mode slider
    kv cap_power_min 18
    kv cap_power_max 55
    kv cap_power_presets "33,45,55"
    kv cap_boost_max 1
    kv cap_pps_first 0
    kv cap_dual_cell 0
    kv cap_dtbo 0
    kv ko_name "opd2407_pps_cpa.ko"
    kv dtbo_active 0
    _raw="$(/system/bin/sh "$CTL" status 2>/dev/null)"
    printf '%s\n' "$_raw" | grep -v -E '^(adapter|device_name|cap_|ko_name|dtbo_active)='
    _boost_live=0
    _loaded="$(printf '%s\n' "$_raw" | sed -n 's/^loaded=//p' | head -n 1)"
    _bp="$(printf '%s\n' "$_raw" | sed -n 's/^boost_param=//p' | head -n 1)"
    _ba="$(printf '%s\n' "$_raw" | sed -n 's/^boost_active=//p' | head -n 1)"
    _bc="$(printf '%s\n' "$_raw" | sed -n 's/^boost=//p' | head -n 1)"
    if [ "$_loaded" = "1" ] && [ "$_bp" = "1" ] && { [ "$_ba" = "1" ] || [ "$_bc" = "1" ]; }; then
      _boost_live=1
    fi
    kv active_boost "$_boost_live"
    kv pps_first 0
    _kver="$(printf '%s\n' "$_raw" | sed -n 's/^kver=//p' | head -n 1)"
    kv matched_firmware "${_kver%%-*}"
    kv hardware_tested 1
    kv batt_i_unit mA
    kv chg_status "$(read_node /sys/class/power_supply/battery/status)"
    _usb_on="$(read_node /sys/class/power_supply/usb/online)"
    [ -z "$_usb_on" ] && _usb_on="$(read_node /sys/class/power_supply/ac/online)"
    kv usb_online "${_usb_on:-0}"
    kv vooc_active "$(read_node /sys/class/oplus_chg/battery/voocchg_ing)"
    _ota="$(getprop ro.build.version.ota)"
    [ -z "$_ota" ] && _ota="$(getprop ro.oplus.version.ota)"
    kv ota_ver "$_ota"
    ufcs_snapshot_emit
    ;;
  apply)        /system/bin/sh "$CTL" apply "$ARG1" ;;
  disable)      /system/bin/sh "$CTL" disable ;;
  set_boost)    /system/bin/sh "$CTL" set_boost "$ARG1" ;;
  set_autoboot) /system/bin/sh "$CTL" set_autoboot "$ARG1" ;;
  clear_fuse)
    rm -f "$SHARED_DIR/boot_tripped" "$SHARED_DIR/boot_pending" 2>/dev/null || true
    sync
    echo "已清除开机熔断标记"
    ;;
  set_ufcs)     ufcs_apply "$ARG1" "$ARG2" ;;
  boot_ufcs)
    ufcs_read_cfg
    if [ "$UFCS_CFG_DISABLE" = "1" ] && [ "$UFCS_CFG_BOOT" = "1" ]; then
      ufcs_apply 1 1 >/dev/null 2>&1 || true
    fi
    ;;
  logs)         /system/bin/sh "$CTL" logs ;;
  *)
    echo "OPD2407 不支持的操作: $ACTION" >&2
    exit 22
    ;;
esac
