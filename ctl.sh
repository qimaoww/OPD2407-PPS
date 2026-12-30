#!/system/bin/sh
# OPD2407-PPS unified control facade for both KSU module and Standalone Root APK.
# Zero partition flashing; 4-layer anti-brick boot protection + SHA-256 verification.

MODDIR="${0%/*}"
# shellcheck disable=SC1091
. "$MODDIR/lib/common.sh"
# shellcheck disable=SC1091
. "$MODDIR/lib/config.sh"
# shellcheck disable=SC1091
. "$MODDIR/lib/runtime.sh"
# shellcheck disable=SC1091
. "$MODDIR/lib/boot_fuse.sh"

case "$1" in
  status)       cmd_status ;;
  apply)        cmd_apply "$2" ;;
  disable)      cmd_disable ;;
  set_boost)    cmd_set_boost "$2" ;;
  dry_run)      cmd_dry_run ;;
  set_autoboot) cmd_set_autoboot "$2" ;;
  boot_run)     cmd_boot_run ;;
  logs)         cmd_logs ;;
  *)
    echo "Usage: $0 {status|apply [18..55]|disable|set_boost <0|1>|dry_run|set_autoboot <0|1>|boot_run|logs}" >&2
    exit 1
    ;;
esac
