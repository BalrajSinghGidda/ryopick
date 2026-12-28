# DRAFT — Ryofiles issue (do not post without Balraj's go-ahead)

**Title:** File-chooser portal / picker mode for Ryofiles?

**Body:**

Hi Clem — student dev here, Ryoku user, Ryofiles fan. The updated look is
lovely, by the way.

I ran into this: upload/save dialogs on Ryoku open the GTK portal picker
(Nautilus-looking), because apps ask xdg-desktop-portal's FileChooser, and
Ryofiles has no portal backend or select-and-return mode. I checked the
Ryoku catalog first and nothing ships a file-chooser portal, so I built a
small proof of concept to see if it could feel right:

**RyoPick** (https://github.com/BalrajSinghGidda/ryopick) — a Python/Gio backend implementing
`org.freedesktop.impl.portal.FileChooser` (OpenFile/SaveFile/SaveFiles,
filters, choices, multi/directory, save + overwrite confirm), with a
Quickshell QML picker styled after Ryofiles' current look, matugen palette,
floating centred via an Umbriel window rule. It's been my daily picker
since 2026-12-28 (routing `ryopick;gtk`, GTK as fallback), with a
19-case keyboard-driven test matrix. Screenshots in the repo.

I'm not trying to fork or compete — I'd much rather this live in Ryofiles
properly one day. Options I'd happily help with, in order of preference:

1. A picker mode in Ryofiles itself (e.g. `ryofiles --chooser` printing
   selected URIs, or a portal backend shipped with Ryofiles), reusing your
   UI and Go backend. I can share everything I learned about the portal
   interface, options parsing, and Umbriel float rules.
2. RyoPick staying a separate small portal that mimics Ryofiles' look, with
   your blessing and maybe a pointer from the Ryofiles README.
3. Nothing — if a picker is out of scope for Ryofiles, that's completely
   fair, and I'll maintain RyoPick standalone.

Known gaps on my side, honestly: modal/transient parenting isn't enforced,
mouse paths aren't automation-tested, and GTK rescue on backend failure is
untested.

Would you be open to any of this? Happy to adapt to however you prefer to
work. Thanks for Ryofiles either way.

— Balraj

---
Pre-post checklist:
- [x] Public repo created, link filled in, screenshots visible
- [x] Licence chosen: MIT, so Clem can actually reuse code
- [ ] Re-check Ryofiles issues for an existing portal/picker thread
- [ ] Balraj reads and approves final wording
