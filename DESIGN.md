# RyoPick — design

RyoPick is Balraj's own `xdg-desktop-portal` FileChooser backend with a
Ryoku-style picker UI, so upload/save dialogs on ryoku stop looking like
GNOME. Claimed 2026-12-28 after finding the "Nautilus" upload window was
really the GTK portal (Nautilus is uninstalled; `umbriel-portals.conf`
routed `FileChooser=gtk`) and that Ryofiles (clem612, pre-alpha, Quickshell
QML + Go) has no portal/picker mode. Catalog check: no Ryoku app ships a
file-chooser portal. Routes considered: own portal (chosen),
termfilechooser+Yazi (parked fallback), upstream picker mode into Ryofiles
(endgame if ours proves out).

Picker UI stack: **Quickshell QML**, chosen by Balraj to match Ryofiles.
Design reference: Ryofiles' updated look (screenshot 2026-12-28) —
near-black surfaces, chamfered/angular panels, lavender accent, slim left
icon rail, folder cards, bottom search pill, Geologica. Palette comes live
from matugen (`~/.cache/ryoku/colors.json`, primary = accent);
no hardcoded accent colour.

## Architecture

```
app ── org.freedesktop.portal.FileChooser (frontend, xdg-desktop-portal)
        │  routes via portals.conf: FileChooser=ryopick;gtk
        ▼
backend/ryopick_portal.py   Python + Gio, session bus name
        │                   org.freedesktop.impl.portal.desktop.ryopick
        │  writes request.json, launches `qs -p picker/`, polls result.json
        ▼
picker/shell.qml            Quickshell FloatingWindow (normal, focusable)
```

- Backend registers `/org/freedesktop/portal/desktop` implementing
  `org.freedesktop.impl.portal.FileChooser`, and exports
  `org.freedesktop.impl.portal.Request` (`Close`) at each request's handle
  path. `Close` on the active request terminates the picker and replies
  response=2; on a queued request it drops it with response=2.
- Requests are served one at a time, FIFO queue — a second dialog waits
  rather than stacking windows.
- Backend↔picker protocol is two JSON files in `$XDG_RUNTIME_DIR/ryopick-*/`
  (`RYOPICK_REQUEST`, `RYOPICK_RESULT` env vars). Request carries mode,
  title, app_id, parent_window, folder, accept_label, current_name,
  multiple/directory/modal flags, filters, current_filter, choices, places,
  recents and remembered sort. The picker lists the folder itself via
  FolderListModel (dirs first, hidden excluded, capped at 2000).
  Result is `{"response": 0|1|2, "uris": [...], "choices": [[id, value]]}`.
  Picker exiting without a result file (window close) = cancelled (1).
- Logging: stderr (journal via the systemd unit) + `~/.local/state/ryopick/portal.log`.
- `parent_window` is received and logged but not yet used for transient-for
  parenting (Wayland xdg-foreign handle); Phase 1+ may wire it if Umbriel
  cooperates. `modal` likewise is recorded, not enforced — the picker is a
  normal floating window.

## Portal interface

Methods (all `oss s a{sv} -> u a{sv}`): `OpenFile`, `SaveFile`, `SaveFiles`
with handle, app_id, parent_window, title, options. Options handled:
`multiple`, `directory`, `filters` (`a(sa(us))`), `current_filter`,
`current_folder`/`current_file`/`files` (`ay`/`aay` paths), `current_name`,
`choices` (`a(ssa(ss)s)`), `modal`, `accept_label`. Results: `uris` (`as`),
`choices` (`a(ss)`), `current_filter`. Response codes: 0 success,
1 user cancelled, 2 ended another way (Close, launch failure).

## Install (user-local, no sudo)

`./install.sh` writes:
- `~/.local/share/xdg-desktop-portal/portals/ryopick.portal`
  (`DBusName=org.freedesktop.impl.portal.desktop.ryopick`,
  `Interfaces=org.freedesktop.impl.portal.FileChooser;`, `UseIn=umbriel;`)
- `~/.local/share/dbus-1/services/org.freedesktop.impl.portal.desktop.ryopick.service`
  (D-Bus activation, `SystemdService=ryopick-portal.service`)
- `~/.config/systemd/user/ryopick-portal.service`
- `~/.local/bin/ryopick-portal` launcher
- `~/.local/share/applications/ryopick.desktop` (NoDisplay; registers the
  `ryopick` app id the Umbriel float rule matches)

Install does **not** change routing. `./uninstall.sh` removes all of it and
forces routing back to GTK.

## Switching routing on/off

```sh
~/Projects/ryopick/tools/switch.sh on    # FileChooser=ryopick;gtk + restart portal
~/Projects/ryopick/tools/switch.sh off   # FileChooser=gtk + restart portal
```

### Fallback story — honest limits

`ryopick;gtk` means the frontend *prefers* RyoPick and lists GTK second.
What that actually buys, to be verified rather than assumed:

- If the RyoPick backend **cannot be activated at all** (missing/broken
  service), the frontend is expected to fall through to GTK. Phase 0 tests
  the happy path and cancel propagation; activation-failure fallback is
  listed as untested until deliberately exercised.
- If the backend **answers** — even with response=2 (launch failure, Close)
  — that answer is final; the frontend does not then open the GTK picker.
  So a picker that crashes mid-request yields a cancelled/failed dialog,
  not a GTK rescue. The backend therefore always replies (never hangs,
  never raises across D-Bus) and treats picker death as cancel.
- Phase 0 was cancel-only, so routing stayed off until Phase 1 selection
  worked; Phase 1 switched it on. Escape hatch: `tools/switch.sh off`.

## Phases

- **Phase 0 (done 2026-12-28)**: portal plumbing + styled cancel-only shell, install/
  switch scripts, end-to-end cancel verified direct and via frontend,
  routing restored to GTK.
- **Phase 1 (MVP, done 2026-12-28)**: real selection — navigate
  places/folders (click, Enter, Back/Up, Alt+Left, Backspace), open
  single/multi (Ctrl/Shift-click, Space, Ctrl+A, count shown), directory
  select, save-with-name + overwrite confirm (Replace/Back), SaveFiles,
  keyboard nav with visible cursor, type-to-filter search pill, portal
  filters (non-matching dimmed + unselectable, chip cycles filters),
  accept_label, boolean/option choices, Ctrl+H hidden toggle,
  current_folder/current_file honoured. Routing switched on
  (`ryopick;gtk`) after the keyboard-driven test matrix
  (`tools/test_matrix.sh`) passed direct and via the frontend.
  Balraj's real upload test passed the same night (EPUB picked through
  RyoPick into chat, intact).
  Known limits at Phase 1: picker tiled under Umbriel;
  `parent_window`/`modal` recorded, not enforced; overwrite check missed
  hidden existing files; listing capped at 2000 entries.
- **Phase 2 (float + polish, done 2026-12-28)**: Umbriel window rule in
  `~/.config/umbriel/user.toml` (`match.app_id = "^ryopick$"`,
  `default_floating` + `default_focused`, 1040×680; snippet in
  `umbriel-window-rule.toml`, backup `user.toml.bak-ryopick`, undo =
  remove the block) — picker floats exactly centred (verified
  `[float 1040x680+279+127]` in the 1599×863 usable area). Recent place
  (backend parses `recently-used.xbel`, existing files, newest first,
  Ctrl+R; OpenFile only, not directory/save), sort name/date/size
  (header chip + Ctrl+S, dirs first, persisted), image thumbnails
  (async, 68px source, ≤20MB, glyph fallback), last-folder + sort memory
  in `~/.local/state/ryopick/state.json` (used only when the app gives
  no `current_folder`/`current_file`), overwrite clash check now uses a
  hidden-inclusive listing. Test matrix grew to 19 cases (recents,
  last-folder, sort-date, sort-size, save-hidden-clash) and passes
  backend + frontend; `drive_test.py` re-focuses the picker before each
  key step (floating + focus-follows-mouse otherwise leaks keys).
  Still open: `parent_window`/`modal` enforcement, mouse-path
  automation, activation-failure GTK fallback unexercised.
- **Later**: recursive search, parent_window transient parenting.

## Phase 3 — packaging + upstream offer (done 2026-12-28)

Done after Balraj's real upload test through the floating picker passed.
Repo published the same night at
[github.com/BalrajSinghGidda/ryopick](https://github.com/BalrajSinghGidda/ryopick)
(MIT); AUR and upstream posts still pending his go-ahead.

- `packaging/PKGBUILD` (+ `ryopick.install`, `.SRCINFO`): `ryopick 0.1.0`,
  arch `any`, depends quickshell/python/python-gobject/xdg-desktop-portal,
  optdepends GTK portal fallback + Umbriel. System layout
  `/usr/share/ryopick/{backend,picker,tools}`, `/usr/bin/ryopick-portal`,
  `ryopick-switch` symlink, portal file, D-Bus service, systemd user unit,
  desktop entry, docs in `/usr/share/doc/ryopick`. Install scriptlet only
  prints routing instructions — packaging never switches the picker.
- `data/` holds the system-layout registration files; `install.sh` still
  generates user-local equivalents. Backend finds the picker relative to
  itself (`../picker`), with `RYOPICK_PICKER_DIR` override, so both layouts
  run the same code.
- Name check: no `ryopick` in pacman sync repos or AUR search (2026-12-28).
- Licence: MIT, chosen by Balraj 2026-12-28 (`LICENSE` in repo,
  PKGBUILD `license=('MIT')`).
- README rewritten for public (why/features/install/limitations/roadmap),
  screenshots committed under `docs/screenshots/`.
- Upstream drafts in `docs/upstream/`: Ryofiles issue (picker-mode offer)
  and Ryostore `ryoku-other-ryopick` submission notes (route checked
  read-only on ryoku.dev/develop + Ryoku-dev/ryostore). Both carry
  pre-post checklists; neither is posted.
- Next steps needing Balraj's go-ahead: post Ryofiles issue, AUR
  submission, Ryostore submission.
