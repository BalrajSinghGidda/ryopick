#!/usr/bin/env bash
# Switch FileChooser routing between RyoPick (with GTK fallback) and GTK.
#   tools/switch.sh on    -> org.freedesktop.impl.portal.FileChooser=ryopick;gtk
#   tools/switch.sh off   -> org.freedesktop.impl.portal.FileChooser=gtk
# Restarts the xdg-desktop-portal user service so it re-reads portals.conf.
set -euo pipefail
conf="${XDG_CONFIG_HOME:-$HOME/.config}/xdg-desktop-portal/umbriel-portals.conf"
case "${1:-}" in
  on)  value="ryopick;gtk" ;;
  off) value="gtk" ;;
  *) echo "usage: $0 on|off" >&2; exit 2 ;;
esac
cp -a "$conf" "$conf.ryopick-bak"
if grep -q '^org\.freedesktop\.impl\.portal\.FileChooser=' "$conf"; then
  sed -i "s|^org\.freedesktop\.impl\.portal\.FileChooser=.*|org.freedesktop.impl.portal.FileChooser=$value|" "$conf"
else
  printf 'org.freedesktop.impl.portal.FileChooser=%s\n' "$value" >> "$conf"
fi
systemctl --user restart xdg-desktop-portal.service
echo "FileChooser=$value (backup: $conf.ryopick-bak); xdg-desktop-portal restarted"
grep '^org\.freedesktop\.impl\.portal\.FileChooser=' "$conf"
