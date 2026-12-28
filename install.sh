#!/usr/bin/env bash
# User-local install only (no sudo). Does NOT change portals.conf routing:
# the GTK picker stays the default until you run tools/switch.sh on.
set -euo pipefail
project="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
config_home="${XDG_CONFIG_HOME:-$HOME/.config}"

mkdir -p "$data_home/xdg-desktop-portal/portals" \
         "$data_home/dbus-1/services" \
         "$data_home/applications" \
         "$config_home/systemd/user" \
         "$HOME/.local/bin"

cat > "$HOME/.local/bin/ryopick-portal" <<EOF
#!/usr/bin/env bash
exec python3 "$project/backend/ryopick_portal.py" "\$@"
EOF
chmod +x "$HOME/.local/bin/ryopick-portal"

cat > "$data_home/xdg-desktop-portal/portals/ryopick.portal" <<'EOF'
[portal]
DBusName=org.freedesktop.impl.portal.desktop.ryopick
Interfaces=org.freedesktop.impl.portal.FileChooser;
UseIn=umbriel;
EOF

cat > "$data_home/dbus-1/services/org.freedesktop.impl.portal.desktop.ryopick.service" <<EOF
[D-BUS Service]
Name=org.freedesktop.impl.portal.desktop.ryopick
Exec=$HOME/.local/bin/ryopick-portal
SystemdService=ryopick-portal.service
EOF

cat > "$config_home/systemd/user/ryopick-portal.service" <<EOF
[Unit]
Description=RyoPick file-chooser portal backend
PartOf=graphical-session.target

[Service]
Type=dbus
BusName=org.freedesktop.impl.portal.desktop.ryopick
ExecStart=$HOME/.local/bin/ryopick-portal
Restart=on-failure

[Install]
WantedBy=graphical-session.target
EOF

# desktop entry so the picker's app id (ryopick) registers with the portal
cat > "$data_home/applications/ryopick.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=RyoPick
Comment=Ryoku-style file picker portal backend
Exec=$HOME/.local/bin/ryopick-portal
NoDisplay=true
EOF

systemctl --user daemon-reload
# make the session bus notice the new activation service without a re-login
busctl --user call org.freedesktop.DBus /org/freedesktop/DBus \
  org.freedesktop.DBus ReloadConfig 2>/dev/null || true
echo "installed: ryopick.portal, D-Bus service, systemd user unit, ~/.local/bin/ryopick-portal"
echo "routing unchanged (GTK still default). Switch on with: $project/tools/switch.sh on"
