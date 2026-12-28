#!/usr/bin/env bash
# Remove the user-local install and make sure routing is back on GTK.
set -euo pipefail
project="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
config_home="${XDG_CONFIG_HOME:-$HOME/.config}"

"$project/tools/switch.sh" off || true
systemctl --user stop ryopick-portal.service 2>/dev/null || true
rm -f "$data_home/xdg-desktop-portal/portals/ryopick.portal" \
      "$data_home/dbus-1/services/org.freedesktop.impl.portal.desktop.ryopick.service" \
      "$config_home/systemd/user/ryopick-portal.service" \
      "$data_home/applications/ryopick.desktop" \
      "$HOME/.local/bin/ryopick-portal"
systemctl --user daemon-reload
echo "uninstalled; portals.conf routing is on gtk"
