if [ -d /offline/repo ] && [ -d /etc/skel ]; then
    mkdir -p "$HOME/Desktop"
    if [ ! -e "$HOME/Desktop/offline-cachy.desktop" ]; then
        cp /usr/share/applications/offline-cachy.desktop "$HOME/Desktop/offline-cachy.desktop" 2>/dev/null || true
        chmod +x "$HOME/Desktop/offline-cachy.desktop" 2>/dev/null || true
    fi
fi
