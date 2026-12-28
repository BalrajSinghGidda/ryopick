// RyoPick picker shell (Phase 0: renders the request, cancel-only).
// Launched by backend/ryopick_portal.py with RYOPICK_REQUEST / RYOPICK_RESULT
// pointing at JSON files. Look follows Ryofiles' updated design: near-black
// chamfered panels, lavender (matugen primary) accent, slim icon rail,
// folder cards, bottom search pill. Palette is read live from matugen's
// colors.json so the system theme wins; fallbacks match the reference.
//@ pragma AppId ryopick

import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io

ShellRoot {
    id: root

    property var request: ({})
    property var entries: []
    property var places: []
    property bool done: false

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

    readonly property string home: Quickshell.env("HOME") || ""
    readonly property string mode: request.mode || "OpenFile"
    readonly property string acceptLabel: request.accept_label
        || (mode === "OpenFile" ? "Open" : "Save")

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
                root.entries = root.request.entries || [];
                root.places = root.request.places || [];
            } catch (e) { console.warn("ryopick: request parse failed", e); }
        }
    }

    FileView {
        id: resultFile
        path: Quickshell.env("RYOPICK_RESULT") || ""
        atomicWrites: true
        printErrors: false
    }

    function finish(response) {
        if (root.done) return;
        root.done = true;
        resultFile.setText(JSON.stringify({ response: response, uris: [] }));
        resultFile.waitForJob();
        Qt.quit();
    }

    function prettySize(n) {
        if (!n) return "";
        const units = ["B", "KB", "MB", "GB"];
        let i = 0;
        while (n >= 1024 && i < units.length - 1) { n /= 1024; i++; }
        return (i === 0 ? n : n.toFixed(1)) + " " + units[i];
    }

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

    FloatingWindow {
        id: window
        title: root.request.title || "RyoPick"
        implicitWidth: 980
        implicitHeight: 640
        minimumSize: Qt.size(720, 480)
        color: root.bg
        onClosed: {
            if (!root.done) {
                root.done = true;
                resultFile.setText(JSON.stringify({ response: 1, uris: [] }));
                resultFile.waitForJob();
            }
        }

        Item {
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: root.finish(1)
            Component.onCompleted: forceActiveFocus()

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
                width: 196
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
                            color: modelData.path === root.request.folder
                                ? root.cardHigh : "transparent"
                            Rectangle {
                                width: 3; height: 16; radius: 2
                                anchors { left: parent.left; leftMargin: 6; verticalCenter: parent.verticalCenter }
                                color: modelData.path === root.request.folder
                                    ? root.accent : "transparent"
                            }
                            Label {
                                text: modelData.name
                                anchors { left: parent.left; leftMargin: 18; verticalCenter: parent.verticalCenter }
                                color: modelData.path === root.request.folder ? root.ink : root.inkDim
                            }
                        }
                    }
                    Item { width: 1; height: 14 }
                    Label {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: root.mode === "OpenFile"
                            ? (root.request.directory ? "Pick a folder" : "Pick a file")
                            : "Save"
                        color: root.inkFaint
                        font.pixelSize: 11
                    }
                    Label {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        visible: !!root.request.current_name
                        text: root.request.current_name || ""
                        color: root.inkDim
                        font.pixelSize: 11
                    }
                    Label {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: "Phase 0 — selection lands in Phase 1 · Esc cancels"
                        color: root.inkFaint
                        font.pixelSize: 10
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
                    anchors { left: parent.left; right: parent.right; top: parent.top
                              margins: 18; topMargin: 14 }
                    text: root.request.title || "RyoPick"
                    font.pixelSize: 17
                    font.bold: true
                }
                Label {
                    anchors { left: parent.left; right: parent.right; top: titleLabel.bottom
                              margins: 18; topMargin: 2 }
                    text: root.request.folder || ""
                    color: root.inkFaint
                    font.pixelSize: 11
                }

                ListView {
                    id: list
                    anchors { left: parent.left; right: parent.right
                              top: titleLabel.bottom; bottom: parent.bottom
                              margins: 14; topMargin: 34 }
                    clip: true
                    spacing: 6
                    model: root.entries
                    delegate: Rectangle {
                        required property var modelData
                        width: list.width
                        height: 42
                        radius: 8
                        color: root.card
                        border.color: root.outline
                        border.width: 1
                        Rectangle {
                            width: 30; height: 30; radius: 7
                            anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                            color: modelData.is_dir ? root.cardHigh : root.pane
                            Label {
                                anchors.centerIn: parent
                                text: modelData.is_dir ? "▸" : "·"
                                color: modelData.is_dir ? root.accent : root.inkFaint
                                font.pixelSize: 15
                            }
                        }
                        Label {
                            anchors { left: parent.left; leftMargin: 50; right: sizeLabel.left
                                      verticalCenter: parent.verticalCenter }
                            text: modelData.name
                            color: modelData.is_dir ? root.ink : root.inkDim
                        }
                        Label {
                            id: sizeLabel
                            anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                            text: modelData.is_dir ? "folder" : root.prettySize(modelData.size)
                            color: root.inkFaint
                            font.pixelSize: 11
                        }
                    }
                    Label {
                        anchors.centerIn: parent
                        visible: root.entries.length === 0
                        text: "Nothing here"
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
                    width: Math.min(430, parent.width - 300)
                    height: 42
                    cut: 12
                    fill: root.card
                    Label {
                        anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                        text: "⌕  Find, go to, or ask"
                        color: root.inkFaint
                    }
                    Label {
                        anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                        text: "/"
                        color: root.inkFaint
                    }
                }

                Rectangle {
                    id: cancelBtn
                    anchors { right: acceptBtn.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    width: 104; height: 42; radius: 10
                    color: cancelMouse.containsMouse ? Qt.lighter(root.accent, 1.08) : root.accent
                    Label {
                        anchors.centerIn: parent
                        text: "Cancel"
                        color: root.accentInk
                        font.bold: true
                    }
                    MouseArea {
                        id: cancelMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.finish(1)
                    }
                }

                Rectangle {
                    id: acceptBtn
                    anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    width: 104; height: 42; radius: 10
                    color: root.card
                    border.color: root.outline
                    opacity: 0.55
                    Label {
                        anchors.centerIn: parent
                        text: root.acceptLabel
                        color: root.inkFaint
                        font.bold: true
                    }
                }

            }
        }
    }
}
