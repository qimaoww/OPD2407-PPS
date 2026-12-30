#!/system/bin/sh
# OPD2407-PPS: Shared config I/O, KO SHA-256 verification, service.d hook & COOL_DOWN helper
[ -n "${_OPD_LIB_CONFIG_LOADED:-}" ] && return 0
_OPD_LIB_CONFIG_LOADED=1

load_cfg() {
  ensure_shared_dir
  PPS_MAX_W=55
  if ksu_module_active; then
    AUTO_START=1
  else
    AUTO_START=0
  fi
  BOOST=0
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
  case "$BOOST" in
    0|1) ;;
    *) BOOST=0 ;;
  esac
}

save_cfg() {
  ensure_shared_dir
  cat > "$CFG" <<EOF
# OPD2407-PPS 共享运行时配置（KSU 模块与 APK 双向同步）
PPS_MAX_W=${PPS_MAX_W}
AUTO_START=${AUTO_START}
BOOST=${BOOST}
EOF
  chmod 644 "$CFG" 2>/dev/null || true
  if ksu_module_active && [ -d "$KSU_MOD_DIR" ]; then
    cp -f "$CFG" "$KSU_MOD_DIR/config.sh" 2>/dev/null || true
  fi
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

install_service_hook() {
  if [ -d /data/adb ]; then
    mkdir -p "$SERVICE_DIR"
    cat > "$SERVICE_HOOK" <<'EOF'
#!/system/bin/sh
# OPD2407-PPS standalone anti-brick boot hook (auto-skips if KSU module is active)
KSU_CTL="/data/adb/modules/opd2407_pps/ctl.sh"
if [ -x "$KSU_CTL" ] && [ ! -f /data/adb/modules/opd2407_pps/disable ] && [ ! -f /data/adb/modules/opd2407_pps/remove ]; then
  exit 0
fi
CTL="/data/adb/opd2407_pps/ctl.sh"
if [ -f "$CTL" ]; then
  /system/bin/sh "$CTL" boot_run >/dev/null 2>&1 &
fi
exit 0
EOF
    chmod 755 "$SERVICE_HOOK"
    return 0
  fi
  return 1
}

remove_service_hook() {
  rm -f "$SERVICE_HOOK" 2>/dev/null || true
}

set_cooldown_force() {
  if [ "$1" = "1" ]; then
    if [ -w /proc/oplus-votable/COOL_DOWN/force_val ] && [ -w /proc/oplus-votable/COOL_DOWN/force_active ]; then
      echo 0 > /proc/oplus-votable/COOL_DOWN/force_val 2>/dev/null || true
      echo 1 > /proc/oplus-votable/COOL_DOWN/force_active 2>/dev/null || true
    fi
  else
    if [ -w /proc/oplus-votable/COOL_DOWN/force_active ]; then
      echo 0 > /proc/oplus-votable/COOL_DOWN/force_active 2>/dev/null || true
    fi
  fi
}
