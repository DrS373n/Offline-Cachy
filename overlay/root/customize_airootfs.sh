#!/usr/bin/env bash
set -euo pipefail
install -d -m 0755 -o liveuser -g liveuser /home/liveuser/Desktop /home/liveuser/.config/autostart
install -m 0755 -o liveuser -g liveuser /usr/share/applications/offline-cachy.desktop /home/liveuser/Desktop/offline-cachy.desktop
printf '[Desktop Entry]\nType=Application\nName=CachyOS Hello\nExec=/usr/bin/cachyos-hello\nHidden=true\n' \
    > /home/liveuser/.config/autostart/cachyos-hello.desktop
chown liveuser:liveuser /home/liveuser/.config/autostart/cachyos-hello.desktop
