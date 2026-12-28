# RyoPick 🗂️

A Ryoku-style file picker for `xdg-desktop-portal`: upload/save dialogs that
look like Ryofiles instead of GNOME. Quickshell QML picker + a small
Python/Gio D-Bus backend implementing
`org.freedesktop.impl.portal.FileChooser`.

**Status: Phase 2** — Phase 1 real selection (navigate places/folders,
open single/multi, directory select, save-with-name + overwrite confirm,
keyboard nav, search filter, portal filters, choices) plus: picker floats
centred + focused via an Umbriel window rule
([umbriel-window-rule.toml](umbriel-window-rule.toml)), Recent place
(Ctrl+R, from `recently-used.xbel`), sort by name/date/size (chip or
Ctrl+S, dirs first, remembered), image thumbnails in rows, last folder
remembered when the app gives no starting point, overwrite check sees
hidden files. Routing on (`ryopick;gtk`); escape hatch is
`tools/switch.sh off`. See [DESIGN.md](DESIGN.md).

Keys: arrows move, Enter opens/confirms, Esc cancels, Backspace up,
Alt+Left back, Ctrl+H hidden files, Ctrl+R recents, Ctrl+S sort,
Ctrl+A select all (multi), Space toggles (multi), `/` or typing filters
the folder.

## Layout

- `backend/ryopick_portal.py` — D-Bus backend (`org.freedesktop.impl.portal.desktop.ryopick`)
- `picker/shell.qml` — Quickshell picker window (matugen palette, Ryofiles look)
- `install.sh` / `uninstall.sh` — user-local install, no sudo, routing untouched
- `tools/switch.sh on|off` — route FileChooser to `ryopick;gtk` or back to `gtk`
- `tools/test_request.py frontend|backend|save` — fire a test request, print response
- `tools/drive_test.py` / `tools/test_matrix.sh` — keyboard-driven test matrix (wtype)

## Try it

```sh
./install.sh
python3 tools/test_request.py backend    # direct backend call; Esc cancels
tools/switch.sh on                       # route real dialogs to RyoPick
python3 tools/test_request.py frontend   # via xdg-desktop-portal frontend
tools/switch.sh off                      # back to GTK (escape hatch)
```

Logs: `~/.local/state/ryopick/portal.log` and
`journalctl --user -u ryopick-portal`.
