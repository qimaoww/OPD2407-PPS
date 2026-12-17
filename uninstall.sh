#!/system/bin/sh
# Stop rootless bridge daemon and restore stock CPA memory table immediately on module uninstall

pkill -f opd2407_ppsd 2>/dev/null || killall opd2407_ppsd 2>/dev/null || true
rmmod opd2407_pps_cpa 2>/dev/null || true
exit 0
