#!/system/bin/sh
# OPD2407-PPS: UFCS disable votable control & snapshot helpers
[ -n "${_OPD_LIB_UFCS_LOADED:-}" ] && return 0
_OPD_LIB_UFCS_LOADED=1

ufcs_read_cfg() {
  UFCS_CFG_DISABLE=0
  UFCS_CFG_BOOT=0
  [ -f "$UFCS_CFG" ] && [ ! -L "$UFCS_CFG" ] || return 0
  _d="$(sed -n 's/^disable=//p' "$UFCS_CFG" 2>/dev/null | head -n 1 | tr -d '\r')"
  _b="$(sed -n 's/^boot_apply=//p' "$UFCS_CFG" 2>/dev/null | head -n 1 | tr -d '\r')"
  case "$_d" in 0|1) UFCS_CFG_DISABLE="$_d" ;; esac
  case "$_b" in 0|1) UFCS_CFG_BOOT="$_b" ;; esac
  [ "$UFCS_CFG_DISABLE" = "1" ] || UFCS_CFG_BOOT=0
}

ufcs_snapshot_emit() {
  ufcs_read_cfg
  if [ -r "$UFCS_ROOT/status" ] && [ -r "$UFCS_ROOT/force_active" ] && [ -r "$UFCS_ROOT/force_val" ]; then
    _act="$(read_node "$UFCS_ROOT/force_active")"
    _val="$(read_node "$UFCS_ROOT/force_val")"
    _eff="$(sed -n 's/^UFCS_DISABLE: effective=.* type=Set_any v=\([01]\)$/\1/p' "$UFCS_ROOT/status" 2>/dev/null | head -n 1)"
    _dis=0
    [ "$_act" = "1" ] && [ "$_val" != "0" ] && _dis=1
    kv cap_ufcs 1
    kv ufcs_available 1
    kv ufcs_disabled "$_dis"
    kv ufcs_effective "${_eff:-0}"
    kv ufcs_boot "$UFCS_CFG_BOOT"
  else
    kv cap_ufcs 0
    kv ufcs_available 0
    kv ufcs_disabled 0
    kv ufcs_effective 0
    kv ufcs_boot 0
  fi
}

ufcs_apply() {
  _dis="$1"
  _boot="${2:-0}"
  case "$_dis:$_boot" in
    0:0|1:0|1:1) ;;
    0:1) _boot=0 ;;
    *) echo "无效的 UFCS 参数" >&2; exit 2 ;;
  esac
  if [ ! -w "$UFCS_ROOT/force_active" ] || [ ! -w "$UFCS_ROOT/force_val" ]; then
    echo "当前设备未暴露可写的 UFCS_DISABLE 接口" >&2
    exit 3
  fi
  if [ "$_dis" = "1" ]; then
    printf '0\n' > "$UFCS_ROOT/force_active" || exit 1
    printf '1\n' > "$UFCS_ROOT/force_val" || exit 1
    printf '1\n' > "$UFCS_ROOT/force_active" || exit 1
  else
    printf '0\n' > "$UFCS_ROOT/force_active" || exit 1
  fi
  mkdir -p "$SHARED_DIR" 2>/dev/null || true
  printf 'format=1\ndisable=%s\nboot_apply=%s\n' "$_dis" "$_boot" > "$UFCS_CFG" 2>/dev/null || true
  chmod 644 "$UFCS_CFG" 2>/dev/null || true
  if [ "$_dis" = "1" ]; then
    echo "已关闭 UFCS 协议"
  else
    echo "已恢复系统默认 UFCS"
  fi
}
