#!/system/bin/sh
# OPD2407-PPS: Shared paths, logging & sysfs primitives
[ -n "${_OPD_LIB_COMMON_LOADED:-}" ] && return 0
_OPD_LIB_COMMON_LOADED=1

SHARED_DIR="/data/adb/opd2407_pps"
KSU_MOD_DIR="/data/adb/modules/opd2407_pps"
CFG="$SHARED_DIR/config.sh"
LOG="$SHARED_DIR/runtime.log"
SHA_FILE="$MODDIR/ko.sha256"
PENDING_FILE="$SHARED_DIR/boot_pending"
TRIPPED_FILE="$SHARED_DIR/boot_tripped"
SERVICE_DIR="/data/adb/service.d"
SERVICE_HOOK="$SERVICE_DIR/opd2407_pps_boot.sh"
BOOT_LOCK="/dev/.opd2407_pps_boot.lock"
MODULE_NAME="opd2407_pps_cpa"
UFCS_CFG="$SHARED_DIR/ufcs.conf"
UFCS_ROOT="/proc/oplus-votable/UFCS_DISABLE"

BOOT_SETTLE_SEC=15
WATCH_WINDOW_SEC=20

PPS_MAX_W=55
AUTO_START=1
BOOST=0

kv() { printf '%s=%s\n' "$1" "$2"; }

ksu_module_active() {
  [ -x "$KSU_MOD_DIR/ctl.sh" ] && [ ! -f "$KSU_MOD_DIR/disable" ] && [ ! -f "$KSU_MOD_DIR/remove" ]
}

get_run_mode() {
  if ksu_module_active; then
    echo "ksu_linked"
  else
    echo "apk_standalone"
  fi
}

ensure_shared_dir() {
  mkdir -p "$SHARED_DIR" 2>/dev/null || true
  if [ ! -f "$CFG" ] && [ -f "$KSU_MOD_DIR/config.sh" ]; then
    cp -f "$KSU_MOD_DIR/config.sh" "$CFG" 2>/dev/null || true
  fi
}

log() {
  ensure_shared_dir
  echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"
}

is_loaded() {
  grep -q "^${MODULE_NAME} " /proc/modules 2>/dev/null
}

read_node() {
  if [ -r "$1" ]; then
    head -n 1 "$1" 2>/dev/null | tr -d '\r'
  fi
}

extract_bracket() {
  printf '%s\n' "$1" | sed -n 's/.*\[\([^]]*\)\].*/\1/p'
}
