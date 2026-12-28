// RyoPick picker (Phase 2: float centered + polish — recents, sort,
// thumbnails, last-folder memory via the backend state file).
// Launched by backend/ryopick_portal.py with RYOPICK_REQUEST / RYOPICK_RESULT
// pointing at JSON files. Look follows Ryofiles' updated design: near-black
// chamfered panels, lavender (matugen primary) accent, slim icon rail,
// bottom search pill. Palette is read live from matugen's colors.json so the
// system theme wins; fallbacks match the reference.
//@ pragma AppId ryopick

import QtQuick
import QtQuick.Shapes
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io

ShellRoot {
    id: root

    property var request: ({})
    property var places: []
    property bool done: false
    property bool ready: false

    // navigation / listing
    property string currentFolder: home
    property var history: []
    property var allEntries: []
    property var visibleEntries: []
    property bool showHidden: false
    property string searchText: ""
    property string sortMode: "name"      // name | date | size (dirs first)
    readonly property bool recentsMode: currentFolder === "recent://"

    // selection
    property var selected: ({})          // path -> true
    property int selectedCount: 0
    property int cursor: 0
    property int anchor: 0

    // save / choices / filters
    property string saveName: ""
    property var choiceValues: ({})      // id -> value string
    property int filterIndex: -1         // index into request.filters, -1 = none
    property bool overwritePending: false
    property var pendingUris: []
    property string notice: ""

    // matugen palette (defaults = reference look if the file is missing)
    property color bg: "#0d0b0f"
    property color pane: "#161418"
    property color card: "#1a181c"
    property color cardHigh: "#252328"
    property color ink: "#e6dfe7"
    property color inkDim: "#c9c2cd"
    property color inkFaint: "#908b95"
    property color accent: "#d1bafb"
    property color accentInk: "#332253"
    property color outline: "#433f48"
    property color danger: "#f2b8b5"

    readonly property string home: Quickshell.env("HOME") || ""
    readonly property string mode: request.mode || "OpenFile"
    readonly property bool isSave: mode === "SaveFile"
    readonly property bool isSaveFiles: mode === "SaveFiles"
    readonly property bool multiple: !!request.multiple
    readonly property bool directoryMode: !!request.directory
    readonly property string acceptLabel: request.accept_label
        || (mode === "OpenFile" ? "Open" : "Save")
    readonly property var filters: request.filters || []
    readonly property var activeFilter: filterIndex >= 0 && filterIndex < filters.length
        ? filters[filterIndex] : null

    readonly property bool canAccept: {
        if (isSave) return saveName.trim().length > 0 && saveName.indexOf("/") < 0;
        if (isSaveFiles) return (request.files || []).length > 0;
        if (directoryMode) return true;   // selected folder, else current folder
        return selectedCount > 0;
    }

    // ---- helpers ----------------------------------------------------------
    function pathToUri(path) {
        // encodeURIComponent leaves ()!'* bare; encode those too so every
        // consumer parses the URI the same way
        const enc = seg => encodeURIComponent(seg)
            .replace(/[()!'*]/g, c => "%" + c.charCodeAt(0).toString(16).toUpperCase());
        return "file://" + path.split("/").map(enc).join("/");
    }
    function folderUrl(path) { return pathToUri(path); }
    function baseName(path) {
        const parts = path.split("/").filter(p => p.length > 0);
        return parts.length ? parts[parts.length - 1] : path;
    }
    function parentOf(path) {
        if (path === "/" || path === "") return "/";
        const trimmed = path.replace(/\/+$/, "");
        const idx = trimmed.lastIndexOf("/");
        return idx <= 0 ? "/" : trimmed.substring(0, idx);
    }
    function joinPath(folder, name) {
        return (folder === "/" ? "" : folder) + "/" + name;
    }
    function prettySize(n) {
        if (!n) return "0 B";
        const units = ["B", "KB", "MB", "GB"];
        let i = 0;
        while (n >= 1024 && i < units.length - 1) { n /= 1024; i++; }
        return (i === 0 ? n : n.toFixed(1)) + " " + units[i];
    }
    function prettyDate(ms) {
        if (!ms) return "";
        const d = new Date(ms);
        const months = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"];
        const now = new Date();
        let s = d.getDate() + " " + months[d.getMonth()];
        if (d.getFullYear() !== now.getFullYear()) s += " " + d.getFullYear();
        return s;
    }
    function isImage(entry) {
        if (entry.is_dir || entry.size > 20 * 1024 * 1024) return false;
        const ext = (entry.name.split(".").pop() || "").toLowerCase();
        return ["png","jpg","jpeg","gif","webp","bmp","avif"].indexOf(ext) >= 0;
    }
    function glyphFor(entry) {
        if (entry.is_dir) return "▸";
        const ext = (entry.name.split(".").pop() || "").toLowerCase();
        if (["png","jpg","jpeg","gif","webp","svg","bmp","avif"].indexOf(ext) >= 0) return "▦";
        if (["mp4","mkv","webm","mov","avi"].indexOf(ext) >= 0) return "▷";
        if (["mp3","flac","ogg","wav","m4a"].indexOf(ext) >= 0) return "♪";
        if (["zip","tar","gz","xz","7z","rar"].indexOf(ext) >= 0) return "▤";
        if (["py","js","ts","qml","c","cpp","h","rs","go","sh","json","toml","md"].indexOf(ext) >= 0) return "</>";
        return "·";
    }

    // ---- filters ----------------------------------------------------------
    function globToRegex(glob) {
        let re = "^";
        for (let i = 0; i < glob.length; i++) {
            const c = glob[i];
            if (c === "*") re += ".*";
            else if (c === "?") re += ".";
            else re += c.replace(/[.+^${}()|[\]\\]/g, "\\$&");
        }
        return new RegExp(re + "$", "i");
    }
    function mimeMatches(mime, name) {
        if (mime === "*/*" || mime === "*") return true;
        const ext = (name.split(".").pop() || "").toLowerCase();
        const map = {
            "image": ["png","jpg","jpeg","gif","webp","svg","bmp","avif","ico"],
            "video": ["mp4","mkv","webm","mov","avi"],
            "audio": ["mp3","flac","ogg","wav","m4a"],
            "text": ["txt","md","csv","log","json","xml","html","css","js","py","qml"],
            "application/pdf": ["pdf"],
            "application/zip": ["zip"]
        };
        if (map[mime]) return map[mime].indexOf(ext) >= 0;
        const top = mime.split("/")[0];
        if (mime.endsWith("/*") && map[top]) return map[top].indexOf(ext) >= 0;
        return false;
    }
    function passesFilter(entry) {
        if (entry.is_dir || !activeFilter) return true;
        const patterns = activeFilter[1] || [];
        if (patterns.length === 0) return true;
        for (let i = 0; i < patterns.length; i++) {
            const type = patterns[i][0], pattern = patterns[i][1];
            if (type === 0 && globToRegex(pattern).test(entry.name)) return true;
            if (type === 1 && mimeMatches(pattern, entry.name)) return true;
        }
        return false;
    }
    function selectable(entry) {
        if (isSave || isSaveFiles) return entry.is_dir;
        if (directoryMode) return entry.is_dir;
        return !entry.is_dir && passesFilter(entry);
    }

    // ---- listing ----------------------------------------------------------
    FolderListModel {
        id: folderModel
        // Recents is a virtual folder; keep the model parked on home then
        folder: root.folderUrl(root.recentsMode ? root.home : root.currentFolder)
        showDirs: true
        showFiles: true
        showHidden: root.showHidden
        showDotAndDotDot: false
        sortField: FolderListModel.Name
        onCountChanged: rebuildTimer.restart()
        onStatusChanged: rebuildTimer.restart()
    }
    // Hidden-inclusive listing of the same folder, only for overwrite
    // clash checks (a hidden existing file must still prompt Replace)
    FolderListModel {
        id: clashModel
        folder: root.folderUrl(root.recentsMode ? root.home : root.currentFolder)
        showDirs: true
        showFiles: true
        showHidden: true
        showDotAndDotDot: false
        onCountChanged: root.rebuildClash()
        onStatusChanged: root.rebuildClash()
    }
    property var clashNames: ({})        // name -> is_dir, hidden included
    function rebuildClash() {
        const out = {};
        for (let i = 0; i < clashModel.count; i++) {
            const name = clashModel.get(i, "fileName");
            if (name) out[name] = clashModel.get(i, "fileIsDir");
        }
        clashNames = out;
    }
    Timer {
        id: focusSaveTimer
        interval: 120
        onTriggered: saveInput.forceActiveFocus()
    }
    Timer {
        id: rebuildTimer
        interval: 30
        onTriggered: root.rebuildEntries()
    }

    function sortEntries(list) {
        const byName = (a, b) =>
            a.name.toLowerCase().localeCompare(b.name.toLowerCase());
        list.sort((a, b) => {
            if (a.is_dir !== b.is_dir) return a.is_dir ? -1 : 1;
            if (sortMode === "date") return (b.mtime - a.mtime) || byName(a, b);
            if (sortMode === "size") return (b.size - a.size) || byName(a, b);
            return byName(a, b);
        });
        return list;
    }
    function cycleSort() {
        sortMode = sortMode === "name" ? "date"
            : sortMode === "date" ? "size" : "name";
        if (!recentsMode) {   // recents keep newest-first order
            allEntries = sortEntries(allEntries.slice());
            applySearch();
        }
    }

    function rebuildEntries() {
        let out = [];
        if (recentsMode) {
            out = (request.recents || []).map(e => ({
                name: e.name, path: e.path, is_dir: false,
                size: e.size, mtime: e.mtime * 1000
            }));
        } else {
            const n = Math.min(folderModel.count, 2000);
            for (let i = 0; i < n; i++) {
                const name = folderModel.get(i, "fileName");
                if (!name) continue;
                const modified = folderModel.get(i, "fileModified");
                out.push({
                    name: name,
                    path: folderModel.get(i, "filePath"),
                    is_dir: folderModel.get(i, "fileIsDir"),
                    size: folderModel.get(i, "fileSize"),
                    mtime: modified ? modified.getTime() : 0
                });
            }
            sortEntries(out);
        }
        allEntries = out;
        applySearch();
        // first load: preselect current_file if the app gave one
        if (!ready) {
            ready = true;
            const cf = request.current_file || "";
            if (cf) {
                const idx = visibleEntries.findIndex(e => e.path === cf);
                if (idx >= 0) {
                    cursor = idx; anchor = idx;
                    if (selectable(visibleEntries[idx])) setSelected(cf, true);
                }
            }
        }
    }
    function applySearch() {
        const q = searchText.trim().toLowerCase();
        visibleEntries = q === "" ? allEntries
            : allEntries.filter(e => e.name.toLowerCase().indexOf(q) >= 0);
        if (cursor >= visibleEntries.length) cursor = Math.max(0, visibleEntries.length - 1);
        list.currentIndex = cursor;
    }

    // ---- navigation -------------------------------------------------------
    function navigate(path, pushHistory) {
        if (!path || path === currentFolder) return;
        if (pushHistory !== false) {
            const h = history.slice(); h.push(currentFolder); history = h;
        }
        currentFolder = path;
        clearSelection();
        cursor = 0; anchor = 0;
        searchText = "";
        searchInput.text = "";
        notice = "";
        rebuildTimer.restart();   // virtual Recents folder emits no model change
    }
    function goBack() {
        if (history.length === 0) return;
        const h = history.slice();
        const prev = h.pop();
        history = h;
        navigate(prev, false);
    }
    function goUp() { navigate(recentsMode ? home : parentOf(currentFolder)); }
    function goRecents() {
        if ((request.recents || []).length > 0) navigate("recent://");
    }

    // ---- selection --------------------------------------------------------
    function clearSelection() { selected = ({}); selectedCount = 0; }
    function setSelected(path, on) {
        const s = Object.assign({}, selected);
        if (on) s[path] = true; else delete s[path];
        selected = s;
        selectedCount = Object.keys(s).length;
    }
    function selectOnly(entry) {
        clearSelection();
        if (selectable(entry)) setSelected(entry.path, true);
    }
    function clickEntry(index, modifiers) {
        const entry = visibleEntries[index];
        if (!entry) return;
        cursor = index;
        list.currentIndex = index;
        rootItem.forceActiveFocus();
        if (isSave || isSaveFiles) {
            if (!entry.is_dir && isSave) { saveName = entry.name; saveInput.text = entry.name; }
            return;
        }
        if (!selectable(entry)) { if (!multiple) clearSelection(); return; }
        if (multiple && (modifiers & Qt.ControlModifier)) {
            setSelected(entry.path, !selected[entry.path]);
            anchor = index;
        } else if (multiple && (modifiers & Qt.ShiftModifier)) {
            const lo = Math.min(anchor, index), hi = Math.max(anchor, index);
            clearSelection();
            for (let i = lo; i <= hi; i++)
                if (selectable(visibleEntries[i])) setSelected(visibleEntries[i].path, true);
        } else {
            selectOnly(entry);
            anchor = index;
        }
    }
    function activateEntry(index) {
        const entry = visibleEntries[index];
        if (!entry) return;
        if (entry.is_dir) { navigate(entry.path); return; }
        if (isSave) { saveName = entry.name; saveInput.text = entry.name; confirm(); return; }
        if (isSaveFiles || directoryMode) return;
        if (!selectable(entry)) return;
        if (!multiple || selectedCount === 0) selectOnly(entry);
        else if (!selected[entry.path]) setSelected(entry.path, true);
        confirm();
    }

    // ---- confirm / finish -------------------------------------------------
    function choicesResult() {
        const out = [];
        const ch = request.choices || [];
        for (let i = 0; i < ch.length; i++)
            out.push([ch[i][0], choiceValues[ch[i][0]] !== undefined
                ? choiceValues[ch[i][0]] : ch[i][3]]);
        return out;
    }
    function finish(response, uris) {
        if (done) return;
        done = true;
        const payload = { response: response, uris: uris || [],
                          choices: choicesResult(),
                          folder: currentFolder, sort: sortMode };
        if (activeFilter) payload.current_filter = activeFilter;
        resultFile.setText(JSON.stringify(payload));
        resultFile.waitForJob();
        Qt.quit();
    }
    function existingEntry(name) {
        // clashNames includes hidden files; allEntries may not
        if (clashNames[name] !== undefined)
            return { name: name, is_dir: clashNames[name] };
        return allEntries.find(e => e.name === name) || null;
    }
    function confirm() {
        if (!canAccept || overwritePending) return;
        if (isSave) {
            const name = saveName.trim();
            const clash = existingEntry(name);
            if (clash && clash.is_dir) { notice = "A folder with that name exists"; return; }
            pendingUris = [pathToUri(joinPath(currentFolder, name))];
            if (clash) { overwritePending = true; return; }
            finish(0, pendingUris);
            return;
        }
        if (isSaveFiles) {
            const names = (request.files || []).map(f => baseName(f));
            pendingUris = names.map(n => pathToUri(joinPath(currentFolder, n)));
            if (names.some(n => existingEntry(n))) { overwritePending = true; return; }
            finish(0, pendingUris);
            return;
        }
        if (directoryMode) {
            const paths = Object.keys(selected);
            finish(0, [pathToUri(paths.length ? paths[0] : currentFolder)]);
            return;
        }
        // keep folder order for multi-select
        const ordered = allEntries.filter(e => selected[e.path]).map(e => pathToUri(e.path));
        const extra = Object.keys(selected).filter(p => !allEntries.some(e => e.path === p));
        finish(0, ordered.concat(extra.map(pathToUri)));
    }

    // ---- request / palette ------------------------------------------------
    FileView {
        id: paletteFile
        path: root.home + "/.cache/ryoku/colors.json"
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                const c = JSON.parse(text());
                if (c.surface) root.bg = c.surface;
                if (c.surfaceContainerLow) root.pane = c.surfaceContainerLow;
                if (c.surfaceContainer) root.card = c.surfaceContainer;
                if (c.surfaceContainerHigh) root.cardHigh = c.surfaceContainerHigh;
                if (c.onSurface) root.ink = c.onSurface;
                if (c.onSurfaceVariant) root.inkDim = c.onSurfaceVariant;
                if (c.outline) root.inkFaint = c.outline;
                if (c.primary) root.accent = c.primary;
                if (c.onPrimary) root.accentInk = c.onPrimary;
                if (c.outlineVariant) root.outline = c.outlineVariant;
                if (c.error) root.danger = c.error;
            } catch (e) { console.warn("ryopick: palette parse failed", e); }
        }
    }

    FileView {
        id: requestFile
        path: Quickshell.env("RYOPICK_REQUEST") || ""
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                root.request = JSON.parse(text());
                root.places = root.request.places || [];
                if (["name", "date", "size"].indexOf(root.request.sort) >= 0)
                    root.sortMode = root.request.sort;
                root.currentFolder = root.request.folder || root.home;
                root.saveName = root.request.current_name
                    || (root.isSave && root.request.current_file
                        ? root.baseName(root.request.current_file) : "");
                const ch = root.request.choices || [];
                const vals = {};
                for (let i = 0; i < ch.length; i++) vals[ch[i][0]] = ch[i][3];
                root.choiceValues = vals;
                if (root.filters.length > 0) {
                    root.filterIndex = 0;
                    const cf = root.request.current_filter;
                    if (cf) {
                        const idx = root.filters.findIndex(f => f[0] === cf[0]);
                        if (idx >= 0) root.filterIndex = idx;
                    }
                }
                rebuildTimer.restart();
                if (root.isSave) focusSaveTimer.restart();
            } catch (e) { console.warn("ryopick: request parse failed", e); }
        }
    }

    FileView {
        id: resultFile
        path: Quickshell.env("RYOPICK_RESULT") || ""
        atomicWrites: true
        printErrors: false
    }

    // ---- components -------------------------------------------------------
    component CutPanel: Shape {
        id: panel
        property color fill: root.pane
        property color stroke: root.outline
        property int cut: 14
        ShapePath {
            fillColor: panel.fill
            strokeColor: panel.stroke
            strokeWidth: 1
            startX: panel.cut; startY: 0
            PathLine { x: panel.width; y: 0 }
            PathLine { x: panel.width; y: panel.height - panel.cut }
            PathLine { x: panel.width - panel.cut; y: panel.height }
            PathLine { x: 0; y: panel.height }
            PathLine { x: 0; y: panel.cut }
            PathLine { x: panel.cut; y: 0 }
        }
    }

    component Label: Text {
        color: root.ink
        font.family: "Geologica"
        font.pixelSize: 13
        elide: Text.ElideRight
    }

    component ActionButton: Rectangle {
        id: btn
        property string label: ""
        property bool primary: false
        property bool enabledBtn: true
        signal clicked()
        width: Math.max(104, btnLabel.implicitWidth + 36)
        height: 42
        radius: 10
        opacity: enabledBtn ? 1 : 0.45
        color: primary ? (btnMouse.containsMouse && enabledBtn
                            ? Qt.lighter(root.accent, 1.08) : root.accent)
                       : (btnMouse.containsMouse ? root.cardHigh : root.card)
        border.color: primary ? "transparent" : root.outline
        border.width: 1
        Label {
            id: btnLabel
            anchors.centerIn: parent
            text: btn.label
            color: btn.primary ? root.accentInk : root.ink
            font.bold: true
        }
        MouseArea {
            id: btnMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: btn.enabledBtn
            onClicked: btn.clicked()
        }
    }

    FloatingWindow {
        id: window
        title: root.request.title || "RyoPick"
        implicitWidth: 1040
        implicitHeight: 680
        minimumSize: Qt.size(760, 500)
        color: root.bg
        onClosed: {
            if (!root.done) {
                root.done = true;
                resultFile.setText(JSON.stringify({ response: 1, uris: [] }));
                resultFile.waitForJob();
            }
        }

        Item {
            id: rootItem
            anchors.fill: parent
            focus: true
            Component.onCompleted: {
                if (root.isSave) saveInput.forceActiveFocus();
                else forceActiveFocus();
            }

            Keys.onPressed: event => {
                if (root.overwritePending) {
                    if (event.key === Qt.Key_Escape) { root.overwritePending = false; event.accepted = true; }
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        root.overwritePending = false; root.finish(0, root.pendingUris); event.accepted = true;
                    }
                    return;
                }
                const ctrl = event.modifiers & Qt.ControlModifier;
                const alt = event.modifiers & Qt.AltModifier;
                if (event.key === Qt.Key_Escape) { root.finish(1); event.accepted = true; }
                else if (ctrl && event.key === Qt.Key_H) {
                    root.showHidden = !root.showHidden; rebuildTimer.restart(); event.accepted = true;
                } else if (ctrl && event.key === Qt.Key_R) {
                    root.goRecents(); event.accepted = true;
                } else if (ctrl && event.key === Qt.Key_S) {
                    root.cycleSort(); event.accepted = true;
                } else if (ctrl && event.key === Qt.Key_A && root.multiple) {
                    root.clearSelection();
                    root.visibleEntries.forEach(e => { if (root.selectable(e)) root.setSelected(e.path, true); });
                    event.accepted = true;
                } else if (ctrl && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                    root.confirm(); event.accepted = true;
                } else if (alt && event.key === Qt.Key_Left) { root.goBack(); event.accepted = true; }
                else if (event.key === Qt.Key_Down) { root.moveCursor(1); event.accepted = true; }
                else if (event.key === Qt.Key_Up) { root.moveCursor(-1); event.accepted = true; }
                else if (event.key === Qt.Key_PageDown) { root.moveCursor(10); event.accepted = true; }
                else if (event.key === Qt.Key_PageUp) { root.moveCursor(-10); event.accepted = true; }
                else if (event.key === Qt.Key_Home) { root.cursor = 0; list.currentIndex = 0; event.accepted = true; }
                else if (event.key === Qt.Key_End) {
                    root.cursor = Math.max(0, root.visibleEntries.length - 1);
                    list.currentIndex = root.cursor; event.accepted = true;
                }
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    root.activateEntry(root.cursor); event.accepted = true;
                }
                else if (event.key === Qt.Key_Backspace) { root.goUp(); event.accepted = true; }
                else if (event.key === Qt.Key_Space && root.multiple) {
                    const e = root.visibleEntries[root.cursor];
                    if (e && root.selectable(e)) root.setSelected(e.path, !root.selected[e.path]);
                    event.accepted = true;
                }
                else if (event.text === "/") { searchInput.forceActiveFocus(); event.accepted = true; }
                else if (event.text.length === 1 && event.text >= " " && !ctrl && !alt) {
                    searchInput.forceActiveFocus();
                    searchInput.text += event.text;
                    event.accepted = true;
                }
            }

            // slim icon rail
            Rectangle {
                id: rail
                width: 52
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                color: root.bg
                Column {
                    anchors { top: parent.top; topMargin: 18; horizontalCenter: parent.horizontalCenter }
                    spacing: 22
                    Repeater {
                        model: ["⌂", "↓", "▦", "▤", "◈"]
                        Label {
                            required property string modelData
                            text: modelData
                            font.pixelSize: 17
                            color: root.inkDim
                            anchors.horizontalCenter: parent.horizontalCenter
                        }
                    }
                }
                Label {
                    text: "RyoPick"
                    rotation: -90
                    color: root.inkFaint
                    font.pixelSize: 11
                    anchors { bottom: parent.bottom; bottomMargin: 44; horizontalCenter: parent.horizontalCenter }
                }
            }

            // places sidebar
            CutPanel {
                id: sidebar
                anchors { left: rail.right; top: parent.top; bottom: bottomBar.top
                          margins: 12; leftMargin: 2; bottomMargin: 8 }
                width: 200
                Column {
                    anchors { fill: parent; margins: 14 }
                    spacing: 4
                    Label { text: "Places"; font.pixelSize: 15; font.bold: true }
                    Item { width: 1; height: 8 }
                    Repeater {
                        model: root.places
                        Rectangle {
                            required property var modelData
                            width: parent.width
                            height: 34
                            radius: 6
                            color: modelData.path === root.currentFolder
                                ? root.cardHigh : (placeMouse.containsMouse ? root.card : "transparent")
                            Rectangle {
                                width: 3; height: 16; radius: 2
                                anchors { left: parent.left; leftMargin: 6; verticalCenter: parent.verticalCenter }
                                color: modelData.path === root.currentFolder
                                    ? root.accent : "transparent"
                            }
                            Label {
                                text: modelData.name
                                anchors { left: parent.left; leftMargin: 18; verticalCenter: parent.verticalCenter }
                                color: modelData.path === root.currentFolder ? root.ink : root.inkDim
                            }
                            MouseArea {
                                id: placeMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: { root.navigate(modelData.path); rootItem.forceActiveFocus(); }
                            }
                        }
                    }
                    Item { width: 1; height: 14 }
                    Label {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: root.isSave ? "Choose a folder and name"
                            : root.isSaveFiles ? "Choose a folder for " + (root.request.files || []).length + " files"
                            : root.directoryMode ? "Pick a folder"
                            : root.multiple ? "Pick files · Ctrl-click for more"
                            : "Pick a file"
                        color: root.inkFaint
                        font.pixelSize: 11
                    }
                    Label {
                        width: parent.width
                        visible: root.selectedCount > 0
                        text: root.selectedCount + " selected"
                        color: root.accent
                        font.pixelSize: 11
                        font.bold: true
                    }
                    Label {
                        width: parent.width
                        visible: root.showHidden
                        text: "Hidden files shown · Ctrl+H"
                        color: root.inkFaint
                        font.pixelSize: 10
                    }
                    Label {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: (root.request.recents || []).length > 0
                            ? "Ctrl+R recent · Ctrl+S sort"
                            : "Ctrl+S sort"
                        color: root.inkFaint
                        font.pixelSize: 10
                    }
                    // choices (boolean toggle / option cycle)
                    Repeater {
                        model: root.request.choices || []
                        Rectangle {
                            required property var modelData
                            width: parent.width
                            height: 36
                            radius: 6
                            color: choiceMouse.containsMouse ? root.card : "transparent"
                            Label {
                                anchors { left: parent.left; right: choiceValue.left
                                          verticalCenter: parent.verticalCenter }
                                text: modelData[1]
                                color: root.inkDim
                                font.pixelSize: 11
                            }
                            Label {
                                id: choiceValue
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                text: {
                                    const opts = modelData[2] || [];
                                    const val = root.choiceValues[modelData[0]];
                                    if (opts.length === 0) return val === "true" ? "On" : "Off";
                                    const found = opts.find(o => o[0] === val);
                                    return found ? found[1] : val;
                                }
                                color: root.accent
                                font.pixelSize: 11
                                font.bold: true
                            }
                            MouseArea {
                                id: choiceMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: {
                                    const opts = modelData[2] || [];
                                    const vals = Object.assign({}, root.choiceValues);
                                    if (opts.length === 0) {
                                        vals[modelData[0]] = vals[modelData[0]] === "true" ? "false" : "true";
                                    } else {
                                        const idx = opts.findIndex(o => o[0] === vals[modelData[0]]);
                                        vals[modelData[0]] = opts[(idx + 1) % opts.length][0];
                                    }
                                    root.choiceValues = vals;
                                }
                            }
                        }
                    }
                }
            }

            // main pane
            CutPanel {
                id: mainPane
                anchors { left: sidebar.right; right: parent.right; top: parent.top
                          bottom: bottomBar.top; margins: 12; leftMargin: 10; bottomMargin: 8 }
                cut: 18

                Label {
                    id: titleLabel
                    anchors { left: parent.left; right: filterChip.left; top: parent.top
                              margins: 18; topMargin: 14; rightMargin: 10 }
                    text: root.request.title || "RyoPick"
                    font.pixelSize: 17
                    font.bold: true
                }
                // sort chip (click / Ctrl+S cycles name -> date -> size)
                Rectangle {
                    id: sortChip
                    anchors { right: parent.right; rightMargin: 16; top: parent.top; topMargin: 12 }
                    width: sortLabel.implicitWidth + 24
                    height: 28
                    radius: 14
                    color: sortMouse.containsMouse ? root.cardHigh : root.card
                    border.color: root.outline
                    Label {
                        id: sortLabel
                        anchors.centerIn: parent
                        text: "⇅ " + (root.sortMode === "name" ? "Name"
                            : root.sortMode === "date" ? "Date" : "Size")
                        color: root.inkDim
                        font.pixelSize: 11
                    }
                    MouseArea {
                        id: sortMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: { root.cycleSort(); rootItem.forceActiveFocus(); }
                    }
                }
                // filter chip (click cycles filters)
                Rectangle {
                    id: filterChip
                    visible: root.activeFilter !== null
                    anchors { right: sortChip.left; rightMargin: 8; top: parent.top; topMargin: 12 }
                    width: visible ? filterLabel.implicitWidth + 24 : 0
                    height: 28
                    radius: 14
                    color: root.card
                    border.color: root.outline
                    Label {
                        id: filterLabel
                        anchors.centerIn: parent
                        text: root.activeFilter ? root.activeFilter[0] : ""
                        color: root.inkDim
                        font.pixelSize: 11
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: root.filters.length > 1
                        onClicked: {
                            root.filterIndex = (root.filterIndex + 1) % root.filters.length;
                            root.applySearch();
                        }
                    }
                }

                // nav row: back / up / breadcrumb
                Row {
                    id: navRow
                    anchors { left: parent.left; right: parent.right; top: titleLabel.bottom
                              margins: 16; topMargin: 8 }
                    spacing: 6
                    Rectangle {
                        width: 30; height: 28; radius: 7
                        color: backMouse.containsMouse ? root.cardHigh : root.card
                        opacity: root.history.length > 0 ? 1 : 0.4
                        Label { anchors.centerIn: parent; text: "←"; color: root.inkDim }
                        MouseArea { id: backMouse; anchors.fill: parent; hoverEnabled: true
                                    onClicked: root.goBack() }
                    }
                    Rectangle {
                        width: 30; height: 28; radius: 7
                        color: upMouse.containsMouse ? root.cardHigh : root.card
                        Label { anchors.centerIn: parent; text: "↑"; color: root.inkDim }
                        MouseArea { id: upMouse; anchors.fill: parent; hoverEnabled: true
                                    onClicked: root.goUp() }
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 80
                        text: root.recentsMode ? "Recent files"
                            : root.currentFolder.replace(root.home, "~")
                        color: root.inkFaint
                        font.pixelSize: 11
                    }
                }

                // save name field
                CutPanel {
                    id: saveField
                    visible: root.isSave
                    anchors { left: parent.left; right: parent.right; top: navRow.bottom
                              margins: 16; topMargin: 10 }
                    height: 42
                    cut: 10
                    fill: root.card
                    stroke: saveInput.activeFocus ? root.accent : root.outline
                    Label {
                        id: saveHint
                        anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
                        text: "Name"
                        color: root.inkFaint
                        font.pixelSize: 11
                    }
                    TextInput {
                        id: saveInput
                        anchors { left: saveHint.right; right: parent.right
                                  leftMargin: 10; rightMargin: 14
                                  verticalCenter: parent.verticalCenter }
                        text: root.saveName
                        color: root.ink
                        font.family: "Geologica"
                        font.pixelSize: 14
                        clip: true
                        onTextChanged: root.saveName = text
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Escape) {
                                if (root.overwritePending) root.overwritePending = false;
                                else root.finish(1);
                                event.accepted = true;
                            }
                            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                if (root.overwritePending) {
                                    root.overwritePending = false;
                                    root.finish(0, root.pendingUris);
                                } else root.confirm();
                                event.accepted = true;
                            }
                            else if (event.key === Qt.Key_Down) { rootItem.forceActiveFocus(); event.accepted = true; }
                        }
                    }
                }
                Label {
                    id: noticeLabel
                    visible: root.notice.length > 0
                    anchors { left: parent.left; top: root.isSave ? saveField.bottom : navRow.bottom
                              margins: 18; topMargin: 6 }
                    text: root.notice
                    color: root.danger
                    font.pixelSize: 11
                }

                ListView {
                    id: list
                    anchors { left: parent.left; right: parent.right
                              top: noticeLabel.visible ? noticeLabel.bottom
                                   : (root.isSave ? saveField.bottom : navRow.bottom)
                              bottom: parent.bottom
                              margins: 14; topMargin: 10 }
                    clip: true
                    spacing: 5
                    model: root.visibleEntries
                    currentIndex: root.cursor
                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        readonly property bool isSelected: !!root.selected[modelData.path]
                        readonly property bool isCursor: index === root.cursor
                        readonly property bool dimmed: !modelData.is_dir
                            && ((root.directoryMode || root.isSave || root.isSaveFiles)
                                || !root.passesFilter(modelData))
                        width: list.width
                        height: 42
                        radius: 8
                        opacity: dimmed ? 0.38 : 1
                        color: isSelected ? root.cardHigh : root.card
                        border.color: isCursor ? root.accent
                            : (isSelected ? root.accent : root.outline)
                        border.width: isCursor || isSelected ? 1.5 : 1
                        Rectangle {
                            visible: parent.isSelected
                            width: 3; height: 20; radius: 2
                            anchors { left: parent.left; leftMargin: 5; verticalCenter: parent.verticalCenter }
                            color: root.accent
                        }
                        Rectangle {
                            width: 34; height: 34; radius: 7
                            anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                            color: modelData.is_dir ? root.cardHigh : root.pane
                            border.color: modelData.is_dir ? root.outline : "transparent"
                            clip: true
                            Label {
                                anchors.centerIn: parent
                                text: root.glyphFor(modelData)
                                color: modelData.is_dir ? root.accent : root.inkFaint
                                font.pixelSize: modelData.is_dir ? 15 : 12
                            }
                            Image {
                                anchors.fill: parent
                                visible: status === Image.Ready
                                source: root.isImage(modelData)
                                    ? root.pathToUri(modelData.path) : ""
                                sourceSize: Qt.size(68, 68)
                                asynchronous: true
                                cache: true
                                fillMode: Image.PreserveAspectCrop
                            }
                        }
                        Label {
                            anchors { left: parent.left; leftMargin: 56; right: metaLabel.left
                                      rightMargin: 12; verticalCenter: parent.verticalCenter }
                            text: modelData.name
                            color: modelData.is_dir || parent.isSelected ? root.ink : root.inkDim
                            font.bold: parent.isSelected || modelData.is_dir
                        }
                        Label {
                            id: metaLabel
                            anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                            text: root.recentsMode
                                ? root.parentOf(modelData.path).replace(root.home, "~")
                                    + (modelData.mtime ? "  ·  " + root.prettyDate(modelData.mtime) : "")
                                : (modelData.is_dir ? "folder ›" : root.prettySize(modelData.size))
                                    + (modelData.mtime ? "  ·  " + root.prettyDate(modelData.mtime) : "")
                            color: root.inkFaint
                            font.pixelSize: 11
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: mouse => root.clickEntry(index, mouse.modifiers)
                            onDoubleClicked: root.activateEntry(index)
                        }
                    }
                    Label {
                        anchors.centerIn: parent
                        visible: root.visibleEntries.length === 0
                        text: root.searchText ? "No matches" : "Nothing here"
                        color: root.inkFaint
                    }
                }
            }

            // bottom search pill + actions
            Item {
                id: bottomBar
                anchors { left: rail.right; right: parent.right; bottom: parent.bottom }
                height: 62

                CutPanel {
                    anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                    width: Math.min(430, parent.width - 320)
                    height: 42
                    cut: 12
                    fill: root.card
                    stroke: searchInput.activeFocus ? root.accent : root.outline
                    Label {
                        anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                        text: "⌕"
                        color: root.inkFaint
                    }
                    TextInput {
                        id: searchInput
                        anchors { left: parent.left; right: parent.right
                                  leftMargin: 38; rightMargin: 30
                                  verticalCenter: parent.verticalCenter }
                        color: root.ink
                        font.family: "Geologica"
                        font.pixelSize: 13
                        clip: true
                        onTextChanged: { root.searchText = text; root.cursor = 0; root.applySearch(); }
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Escape) {
                                if (text.length > 0) text = "";
                                else root.finish(1);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Down) { root.moveCursor(1); event.accepted = true; }
                            else if (event.key === Qt.Key_Up) { root.moveCursor(-1); event.accepted = true; }
                            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                root.activateEntry(root.cursor); event.accepted = true;
                            }
                        }
                    }
                    Label {
                        anchors { left: parent.left; leftMargin: 38; verticalCenter: parent.verticalCenter }
                        visible: searchInput.text.length === 0
                        text: "Find in this folder"
                        color: root.inkFaint
                    }
                    Label {
                        anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                        text: "/"
                        color: root.inkFaint
                    }
                }

                ActionButton {
                    id: cancelBtn
                    anchors { right: acceptBtn.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    label: "Cancel"
                    onClicked: root.finish(1)
                }
                ActionButton {
                    id: acceptBtn
                    anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    label: root.acceptLabel + (root.multiple && root.selectedCount > 1
                        ? " (" + root.selectedCount + ")" : "")
                    primary: true
                    enabledBtn: root.canAccept
                    onClicked: root.confirm()
                }
            }

            // overwrite confirmation overlay
            Rectangle {
                id: overwriteOverlay
                visible: root.overwritePending
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.55)
                MouseArea { anchors.fill: parent }
                CutPanel {
                    anchors.centerIn: parent
                    width: 420
                    height: 190
                    cut: 16
                    fill: root.pane
                    stroke: root.accent
                    Column {
                        anchors { fill: parent; margins: 22 }
                        spacing: 10
                        Label {
                            text: "Replace existing file?"
                            font.pixelSize: 16
                            font.bold: true
                        }
                        Label {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            text: root.pendingUris.map(u => decodeURIComponent(u.split("/").pop())).join(", ")
                                + " already exists in " + root.currentFolder.replace(root.home, "~") + "."
                            color: root.inkDim
                            font.pixelSize: 12
                        }
                        Item { width: 1; height: 12 }
                        Row {
                            anchors.right: parent.right
                            spacing: 10
                            ActionButton {
                                label: "Back"
                                onClicked: { root.overwritePending = false; rootItem.forceActiveFocus(); }
                            }
                            ActionButton {
                                label: "Replace"
                                primary: true
                                onClicked: { root.overwritePending = false; root.finish(0, root.pendingUris); }
                            }
                        }
                    }
                }
            }
        }
    }

    function moveCursor(delta) {
        if (visibleEntries.length === 0) return;
        cursor = Math.max(0, Math.min(visibleEntries.length - 1, cursor + delta));
        list.currentIndex = cursor;
        list.positionViewAtIndex(cursor, ListView.Contain);
    }
}
