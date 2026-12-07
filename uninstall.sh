#!/system/bin/sh
# Restore stock CPA memory table immediately on module uninstall

rmmod opd2407_pps_cpa 2>/dev/null || true
exit 0
