# RyoPick 🗂️

A Ryoku-style file picker for `xdg-desktop-portal` — upload and save dialogs
that look like Ryofiles instead of GNOME.

![RyoPick picker](docs/screenshots/ryopick.png)

## Why

On Ryoku, upload dialogs popped a Nautilus-looking window even with Nautilus
uninstalled. That window is the GTK portal backend
(`xdg-desktop-portal-gtk`): apps ask the **xdg-desktop-portal FileChooser**
service, not your file manager, and the config routed it to `gtk`. Ryofiles
has no portal/picker mode, and no Ryoku app shipped a file-chooser portal —
so RyoPick is one: a small Python/Gio D-Bus backend implementing
`org.freedesktop.impl.portal.FileChooser`, with a Quickshell QML picker in
Ryofiles' updated look (near-black chamfered panels, lavender accent, slim
icon rail, bottom search pill), palette read live from matugen.

![Multi-select](docs/screenshots/ryopick-multi.png)

## Features

- Open single / multiple files, directory select, SaveFile and SaveFiles
  with name field and overwrite confirmation (sees hidden files too)
- Portal options honoured: `multiple`, `directory`, `filters` /
  `current_filter` (non-matching files dimmed, filter chip cycles),
  `current_folder` / `current_file` / `current_name`, `choices`,
  `accept_label`
- Places sidebar (Home, Downloads, Documents, Pictures, Projects, plus
  Recent from `recently-used.xbel` on open-file requests, Ctrl+R)
- Sort by name / date / size (chip or Ctrl+S, dirs first, remembered),
  image thumbnails, last-folder memory
- Keyboard-first: arrows, Enter, Esc, Backspace up, Alt+Left back,
  Ctrl+H hidden files, Ctrl+A / Space multi-select, `/` or typing filters
  the current folder
- Floats centred and focused on Umbriel via a window rule
  ([umbriel-window-rule.toml](umbriel-window-rule.toml))
- Strict `file://` URI encoding, FIFO request queue, `Request.Close`
  handling, never-hang guard — the backend always replies

## Install

Requirements: Quickshell (`qs`), Python 3 with PyGObject,
`xdg-desktop-portal`, and `xdg-desktop-portal-gtk` for the fallback.
Built for Ryoku/Umbriel: the portal file declares `UseIn=umbriel` and
`tools/switch.sh` edits `umbriel-portals.conf`, so other compositors
need those two adjusted. Geologica is used if installed.

### User-local (no sudo)

```sh
git clone https://github.com/BalrajSinghGidda/ryopick.git && cd ryopick
./install.sh            # installs backend, portal file, user unit
tools/switch.sh on      # route FileChooser to ryopick;gtk
```

Install does not change routing; `switch.sh on` does, keeping GTK as the
listed fallback. **Escape hatch:** `tools/switch.sh off` puts routing back
to GTK instantly. `./uninstall.sh` removes the user-local install and
restores GTK routing.

### Arch package

`packaging/PKGBUILD` builds a system package (`/usr/share/ryopick`,
`/usr/bin/ryopick-portal`, `ryopick-switch` helper):

```sh
cd packaging && makepkg -si
ryopick-switch on
```

Prepared but not yet published to the AUR.

### Float-centred on Umbriel

Append [umbriel-window-rule.toml](umbriel-window-rule.toml) to
`~/.config/umbriel/user.toml` (back it up first), then
`umbriel config validate`. Without it the picker still works, it just tiles
like a normal window.

## How it works

```
app ── org.freedesktop.portal.FileChooser (xdg-desktop-portal frontend)
        │  portals.conf: FileChooser=ryopick;gtk
        ▼
backend/ryopick_portal.py   Python + Gio session-bus service
        │  JSON request/result files in $XDG_RUNTIME_DIR
        ▼
picker/shell.qml            Quickshell FloatingWindow
```

Backend and picker resolve each other relative to their own location
(`RYOPICK_PICKER_DIR` overrides), so the same tree works user-local and
packaged. Details in [DESIGN.md](DESIGN.md). Logs:
`~/.local/state/ryopick/portal.log` (picker stderr in `picker.log`
beside it), `journalctl --user -u ryopick-portal`. Sort + last-folder
state lives in `~/.local/state/ryopick/state.json`.

## Honest limitations

- `parent_window` / `modal` are received and logged, not enforced — the
  picker is a normal floating window, not transient-for the parent.
- GTK fallback covers routing preference; if the RyoPick backend answers a
  request at all, GTK does not rescue that request. Activation-failure
  fallthrough is untested.
- Mouse paths work but the automated matrix is keyboard-driven
  (19 cases, backend + frontend: `tools/test_matrix.sh`).
- Thumbnail performance in huge image folders is unmeasured.
- Palette assumes Ryoku's matugen `~/.cache/ryoku/colors.json`; elsewhere
  it falls back to built-in colours.

## Roadmap

- AUR submission
- Offer upstream: picker mode for Ryofiles / Ryostore `ryoku-other-*`
  submission (drafts in [docs/upstream/](docs/upstream/))
- Modal/transient parenting if Umbriel cooperates

## Licence

MIT — see [LICENSE](LICENSE).
