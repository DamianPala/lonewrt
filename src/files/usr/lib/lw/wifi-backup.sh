#!/bin/sh
# R122: JSON as for the page scan, with dBm and SSID hex for exact matching.
# The caller can wrap this command in a shorter timeout for its remaining cycle budget.
lw_wifi_backup_scan_saved() {
    /usr/libexec/lw-wifi-backup-action scan-saved
}

# R118e/R120: call at boot before consuming the persistent list.
lw_wifi_backup_cleanup() {
    /usr/libexec/lw-wifi-backup-action cleanup
}
