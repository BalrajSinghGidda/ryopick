# RyoPick 🗂️

A Ryoku-style file picker for `xdg-desktop-portal`: upload/save dialogs that
look like Ryofiles instead of GNOME. Quickshell QML picker + a small
Python/Gio D-Bus backend implementing
`org.freedesktop.impl.portal.FileChooser`.

**Status: Phase 0** — portal plumbing and the styled shell work end to end,
but the picker is cancel-only (selection is Phase 1). Keep routing on GTK
for daily use until then. See [DESIGN.md](DESIGN.md).

## Layout

- `backend/ryopick_portal.py` — D-Bus backend (`org.freedesktop.impl.portal.desktop.ryopick`)
- `picker/shell.qml` — Quickshell picker window (matugen palette, Ryofiles look)
- `install.sh` / `uninstall.sh` — user-local install, no sudo, routing untouched
- `tools/switch.sh on|off` — route FileChooser to `ryopick;gtk` or back to `gtk`
- `tools/test_request.py frontend|backend|save` — fire a test request, print response

## Try it

```sh
./install.sh
python3 tools/test_request.py backend    # direct backend call; Esc cancels
tools/switch.sh on                       # route real dialogs to RyoPick
python3 tools/test_request.py frontend   # via xdg-desktop-portal frontend
tools/switch.sh off                      # back to GTK (do this after Phase 0 tests)
```

Logs: `~/.local/state/ryopick/portal.log` and
`journalctl --user -u ryopick-portal`.
