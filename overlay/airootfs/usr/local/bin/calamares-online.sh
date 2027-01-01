#!/usr/bin/env bash

set -euo pipefail

settings="/usr/share/calamares/settings_offline.conf"
log="/home/liveuser/cachy-install.log"

if [[ ! -r "$settings" ]]; then
    printf 'Offline Calamares settings are missing: %s\n' "$settings" >&2
    exit 1
fi

sudo install -m 0644 "$settings" /etc/calamares/settings.conf
inxi -F > "$log" 2>&1 || true

exec /usr/local/bin/pkexec-wrapper calamares -D6 >> "$log" 2>&1
