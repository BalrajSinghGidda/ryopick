# DRAFT — Ryostore submission (do not submit without Balraj's go-ahead)

Route checked 2026-12-28 (read-only): ryoku.dev/develop + Ryoku-dev/ryostore.
RyoPick is not a subshell/widget, so it goes in as **`ryoku-other-ryopick`**:
own GitHub repo with that name, first sentence of the description says what
it is, submission via the `ryostore` tooling (`ryostore new/test/submit`,
per ryostore CONTRIBUTING.md) which opens the PR. PRs land on `unstable-dev`
first; stable later. Requirements noted: 5+ real screenshots ≥1280×720,
README under 250 words for the store listing, declare everything it touches
(access), follow Ryoku colours/styles, live with it a few days first.

## Listing draft

**Name:** `ryoku-other-ryopick`

**Description (first sentence = what it is):**
RyoPick is a file-chooser portal backend for Ryoku: upload and save dialogs
that look like Ryofiles instead of GNOME. A small Python/Gio D-Bus service
implements xdg-desktop-portal's FileChooser; the picker is Quickshell QML in
Ryofiles' look, coloured live from matugen, floating centred on Umbriel.
Open single/multi, directory select, save with overwrite confirm, filters,
choices, recents, sort, thumbnails, keyboard-first. GTK stays the listed
fallback and one command switches routing back.

**Access declarations (draft, verify against final code):**
- files: "Reads directory listings and recently-used.xbel to show the
  picker; returns chosen paths to the requesting app. Writes only its own
  state/log under ~/.local/state/ryopick."
- network: none.
- keybinds: none global; keys only inside the picker window.
- config touched on opt-in only: portals.conf routing (switch command,
  backed up), Umbriel window rule (manual append, documented).

## Gaps before submitting

- [ ] Store naming: public repo is `BalrajSinghGidda/ryopick` (decided
      2026-12-28); still to settle whether Ryostore needs a
      `ryoku-other-ryopick` repo/wrapper or can point at `ryopick`
- [ ] 5 screenshots ≥1280×720, all different, in real use (have 2)
- [ ] Store README <250 words (main README is longer; write short variant)
- [x] Licence chosen: MIT (LICENSE in repo)
- [ ] `ryostore new/test` run locally, checks green
- [ ] Light style + second screen sanity (develop page asks; single-screen
      Dell here — note it honestly in the PR)
- [ ] Balraj approves submission
