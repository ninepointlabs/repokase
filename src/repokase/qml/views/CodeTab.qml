import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Repokase
import "../components"
import "fmt.js" as Fmt

// In-repo Code & Commits browser: branch/tag switcher, directory tree,
// line-numbered file viewer, commit history, and inline commit diffs.
ColumnLayout {
    id: root
    spacing: Theme.spaceLg
    signal copied(string what)

    property string subTab: "files" // files | commits
    property bool renderMarkdown: true

    readonly property var refOptions: {
        const out = []
        for (const b of (Code.branches || [])) out.push({ text: b, value: b })
        for (const t of (Code.tags || [])) out.push({ text: "tag: " + t, value: t })
        if (out.length === 0 && Code.ref) out.push({ text: Code.ref, value: Code.ref })
        return out
    }
    readonly property var crumbs: {
        const p = Code.hasFile ? (Code.file.path || "") : (Code.path || "")
        if (!p) return []
        const parts = p.split("/")
        const out = []
        for (let i = 0; i < parts.length; i++) {
            out.push({ label: parts[i], path: parts.slice(0, i + 1).join("/"), isFile: Code.hasFile && i === parts.length - 1 })
        }
        return out
    }
    readonly property bool isMarkdownFile: {
        const name = (Code.file.name || "").toLowerCase()
        return name.endsWith(".md") || name.endsWith(".markdown")
    }
    readonly property string numberedLines: {
        const txt = Code.file.content || ""
        if (!txt) return ""
        const lines = txt.split("\n")
        const pad = String(lines.length).length
        const out = []
        for (let i = 0; i < lines.length; i++) {
            out.push(String(i + 1).padStart(pad, " ") + " │ " + lines[i])
        }
        return out.join("\n")
    }

    function fmtSize(bytes) {
        if (!bytes) return ""
        if (bytes >= 1024 * 1024) return (bytes / (1024 * 1024)).toFixed(1) + " MB"
        if (bytes >= 1024) return (bytes / 1024).toFixed(1) + " KB"
        return bytes + " B"
    }

    onVisibleChanged: {
        if (visible && Detail.hasRepo && Code.nodeId !== Detail.nodeId) {
            Code.loadRepo(Detail.nodeId)
        }
    }
    Connections {
        target: Detail
        function onChanged() {
            if (root.visible && Detail.hasRepo && Code.nodeId !== Detail.nodeId) {
                Code.loadRepo(Detail.nodeId)
            }
        }
    }

    // --------------------------------------------------------- top bar
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.spaceMd

        RkComboBox {
            label: "Ref"
            accentNonDefault: false
            model: root.refOptions
            current: Code.ref
            onPicked: (v) => {
                Code.setRef(v)
                if (root.subTab === "commits") Code.loadCommits()
            }
        }

        RkChip {
            text: "Files"
            checked: root.subTab === "files"
            tone: Theme.accent
            onClicked: root.subTab = "files"
        }
        RkChip {
            text: "Commits"
            checked: root.subTab === "commits"
            tone: Theme.accent
            onClicked: {
                root.subTab = "commits"
                if ((Code.commits || []).length === 0 && !Code.commitsLoading) Code.loadCommits()
            }
        }

        Item { Layout.fillWidth: true }

        RkButton {
            variant: "secondary"
            text: (Code.loading || Code.commitsLoading) ? "Refreshing…" : "Refresh"
            enabled: !Code.loading && !Code.commitsLoading
            onClicked: {
                if (root.subTab === "commits") Code.loadCommits()
                else if (Code.hasFile) Code.openFile(Code.file.path)
                else Code.openDir(Code.path)
            }
        }
    }

    // ===================================================== FILES SUB-TAB
    ColumnLayout {
        visible: root.subTab === "files"
        Layout.fillWidth: true
        spacing: Theme.spaceMd

        // Breadcrumbs
        Flow {
            Layout.fillWidth: true
            spacing: Theme.spaceXs
            RkButton {
                variant: "ghost"
                text: Detail.repo.name || "root"
                onClicked: Code.openDir("")
            }
            Repeater {
                model: root.crumbs
                Row {
                    required property var modelData
                    spacing: Theme.spaceXs
                    RkText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "/"
                        muted: true
                        role: "small"
                    }
                    RkButton {
                        variant: "ghost"
                        text: modelData.label
                        enabled: !modelData.isFile
                        onClicked: Code.openDir(modelData.path)
                    }
                }
            }
        }

        RkBusyBar { Layout.fillWidth: true; running: Code.loading || Code.fileLoading }
        RkNotice { Layout.fillWidth: true; kind: "danger"; text: Code.error || Code.fileError }

        // Directory listing
        Rectangle {
            Layout.fillWidth: true
            visible: !Code.hasFile && ((Code.entries || []).length > 0 || Code.path.length > 0)
            implicitHeight: dirCol.implicitHeight
            color: Theme.bgSunken
            radius: Theme.radius
            border.width: Theme.borderWidth
            border.color: Theme.border
            clip: true

            ColumnLayout {
                id: dirCol
                width: parent.width
                spacing: 0

                // Parent dir row
                T.AbstractButton {
                    id: upRow
                    visible: Code.path.length > 0
                    Layout.fillWidth: true
                    implicitHeight: Theme.controlHeight + Theme.spaceXs
                    hoverEnabled: true
                    onClicked: Code.goUp()
                    background: Rectangle {
                        color: upRow.hovered ? Theme.hoverFill : "transparent"
                        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: Theme.borderWidth; color: Theme.border }
                    }
                    contentItem: RowLayout {
                        spacing: Theme.spaceMd
                        RkText { text: "↩"; muted: true }
                        RkText { text: ".."; font.weight: Font.DemiBold; secondary: true }
                        Item { Layout.fillWidth: true }
                    }
                    leftPadding: Theme.panelPadding
                    rightPadding: Theme.panelPadding
                }

                Repeater {
                    model: Code.entries
                    T.AbstractButton {
                        id: entryRow
                        required property var modelData
                        required property int index
                        readonly property bool isDir: modelData.type === "dir"
                        Layout.fillWidth: true
                        implicitHeight: Theme.controlHeight + Theme.spaceXs
                        hoverEnabled: true
                        focusPolicy: Qt.StrongFocus
                        onClicked: {
                            if (isDir) Code.openDir(modelData.path)
                            else Code.openFile(modelData.path)
                        }
                        Keys.onReturnPressed: clicked()

                        background: Rectangle {
                            color: entryRow.hovered ? Theme.hoverFill : "transparent"
                            Rectangle {
                                visible: entryRow.index < (Code.entries || []).length - 1
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                height: Theme.borderWidth
                                color: Theme.border
                            }
                            RkFocusFrame { shown: entryRow.activeFocus && entryRow.focusReason !== Qt.MouseFocusReason; anchors.margins: 0 }
                        }

                        contentItem: RowLayout {
                            spacing: Theme.spaceMd
                            RkText {
                                Layout.preferredWidth: Theme.fontBody
                                text: entryRow.isDir ? "▸" : "·"
                                color: entryRow.isDir ? Theme.accent : Theme.fgMuted
                                font.weight: Font.Bold
                            }
                            RkText {
                                Layout.fillWidth: true
                                text: entryRow.modelData.name + (entryRow.isDir ? "/" : "")
                                font.weight: entryRow.isDir ? Font.DemiBold : Font.Normal
                            }
                            RkText {
                                visible: !entryRow.isDir && entryRow.modelData.size > 0
                                text: root.fmtSize(entryRow.modelData.size)
                                role: "caption"
                                muted: true
                            }
                        }
                        leftPadding: Theme.panelPadding
                        rightPadding: Theme.panelPadding
                    }
                }
            }
        }

        RkText {
            visible: !Code.hasFile && !Code.loading && (Code.entries || []).length === 0 && !Code.error
            text: "This repository or folder is empty."
            muted: true
        }

        // File viewer
        Rectangle {
            Layout.fillWidth: true
            visible: Code.hasFile
            implicitHeight: fileViewCol.implicitHeight
            color: Theme.bgSunken
            radius: Theme.radius
            border.width: Theme.borderWidth
            border.color: Theme.border
            clip: true

            ColumnLayout {
                id: fileViewCol
                width: parent.width
                spacing: 0

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: Theme.controlHeight + Theme.spaceMd
                    color: Theme.bgInset
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.panelPadding
                        anchors.rightMargin: Theme.spaceMd
                        spacing: Theme.spaceMd

                        RkButton { variant: "ghost"; text: "← Files"; hint: "Esc"; onClicked: Code.closeFile() }
                        RkText { text: Code.file.name || ""; font.weight: Font.DemiBold }
                        RkText {
                            visible: (Code.file.lines || 0) > 0
                            text: Code.file.lines + " lines · " + root.fmtSize(Code.file.size)
                            role: "caption"
                            muted: true
                        }
                        Item { Layout.fillWidth: true }
                        RkChip {
                            visible: root.isMarkdownFile && !Code.file.is_binary
                            text: root.renderMarkdown ? "Raw" : "Rendered"
                            onClicked: root.renderMarkdown = !root.renderMarkdown
                        }
                        RkButton {
                            visible: !Code.file.is_binary && (Code.file.content || "").length > 0
                            variant: "ghost"
                            text: "Copy"
                            onClicked: { Repos.copy(Code.file.content); root.copied(Code.file.name || "file") }
                        }
                        RkButton {
                            visible: (Code.file.html_url || "").length > 0
                            variant: "ghost"
                            text: "GitHub ↗"
                            onClicked: Repos.openUrl(Code.file.html_url)
                        }
                    }
                    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: Theme.borderWidth; color: Theme.border }
                }

                RkText {
                    visible: !!Code.file.is_binary
                    Layout.margins: Theme.panelPadding
                    text: "Binary file or file larger than 1 MB. Open on GitHub to view or download."
                    role: "small"
                    muted: true
                }

                // Rendered Markdown preview for .md files
                Text {
                    visible: !Code.file.is_binary && root.isMarkdownFile && root.renderMarkdown && (Code.file.content || "").length > 0
                    Layout.fillWidth: true
                    Layout.margins: Theme.panelPadding
                    text: Code.file.content || ""
                    textFormat: Text.MarkdownText
                    color: Theme.fg
                    linkColor: Theme.accent
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontBody
                    wrapMode: Text.WordWrap
                    lineHeight: 1.45
                    onLinkActivated: (url) => {
                        if (url.startsWith("https://") || url.startsWith("http://")) Qt.openUrlExternally(url)
                    }
                }

                // Line-numbered source code view
                Rectangle {
                    visible: !Code.file.is_binary && (!root.isMarkdownFile || !root.renderMarkdown) && (Code.file.content || "").length > 0
                    Layout.fillWidth: true
                    implicitHeight: Math.max(12 * Theme.fontSmall, Math.min(40 * Theme.fontSmall, codeEdit.contentHeight + 2 * Theme.spaceLg))
                    color: Theme.bgInset

                    Flickable {
                        id: codeFlick
                        anchors.fill: parent
                        anchors.margins: Theme.spaceLg
                        contentWidth: Math.max(width, codeEdit.contentWidth)
                        contentHeight: codeEdit.contentHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        T.ScrollBar.vertical: RkScrollBar {}

                        TextEdit {
                            id: codeEdit
                            text: root.numberedLines
                            readOnly: true
                            selectByMouse: true
                            color: Theme.fg
                            selectionColor: Theme.selection
                            selectedTextColor: Theme.fg
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSmall
                        }
                    }
                }
            }
        }
    }

    // =================================================== COMMITS SUB-TAB
    ColumnLayout {
        visible: root.subTab === "commits"
        Layout.fillWidth: true
        spacing: Theme.spaceLg

        RkBusyBar { Layout.fillWidth: true; running: Code.commitsLoading || Code.commitLoading }
        RkNotice { Layout.fillWidth: true; kind: "danger"; text: Code.commitsError }

        // Commit list
        Rectangle {
            Layout.fillWidth: true
            visible: !Code.hasCommit && (Code.commits || []).length > 0
            implicitHeight: commitsCol.implicitHeight
            color: Theme.bgSunken
            radius: Theme.radius
            border.width: Theme.borderWidth
            border.color: Theme.border
            clip: true

            ColumnLayout {
                id: commitsCol
                width: parent.width
                spacing: 0

                Repeater {
                    model: Code.commits
                    T.AbstractButton {
                        id: cRow
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        implicitHeight: cInner.implicitHeight + 2 * Theme.spaceMd
                        hoverEnabled: true
                        focusPolicy: Qt.StrongFocus
                        onClicked: Code.openCommit(modelData.sha)
                        Keys.onReturnPressed: clicked()

                        background: Rectangle {
                            color: cRow.hovered ? Theme.hoverFill : "transparent"
                            Rectangle {
                                visible: cRow.index < (Code.commits || []).length - 1
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                height: Theme.borderWidth
                                color: Theme.border
                            }
                            RkFocusFrame { shown: cRow.activeFocus && cRow.focusReason !== Qt.MouseFocusReason; anchors.margins: 0 }
                        }

                        contentItem: RowLayout {
                            id: cInner
                            spacing: Theme.spaceLg
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 0
                                spacing: Theme.spaceXxs
                                RkText {
                                    Layout.fillWidth: true
                                    text: cRow.modelData.subject
                                    font.weight: Font.DemiBold
                                }
                                RkText {
                                    Layout.fillWidth: true
                                    role: "caption"
                                    muted: true
                                    text: cRow.modelData.author + " · " + Fmt.ago(cRow.modelData.date, Repos.now)
                                }
                            }
                            RkBadge { text: cRow.modelData.short_sha; tone: Theme.accent }
                        }
                        leftPadding: Theme.panelPadding
                        rightPadding: Theme.panelPadding
                        topPadding: Theme.spaceMd
                        bottomPadding: Theme.spaceMd
                    }
                }
            }
        }

        // Commit detail diff
        ColumnLayout {
            id: commitDetail
            visible: Code.hasCommit
            Layout.fillWidth: true
            spacing: Theme.spaceXl
            readonly property var c: Code.selectedCommit || ({})

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.spaceMd
                RkButton { variant: "ghost"; text: "← All commits"; hint: "Esc"; onClicked: Code.closeCommit() }
                RkBadge { text: commitDetail.c.short_sha || ""; tone: Theme.accent; filled: true }
                RkText {
                    visible: (commitDetail.c.files || []).length > 0
                    text: "+" + (commitDetail.c.additions || 0)
                    role: "small"
                    color: Theme.success
                }
                RkText {
                    visible: (commitDetail.c.files || []).length > 0
                    text: "-" + (commitDetail.c.deletions || 0)
                    role: "small"
                    color: Theme.danger
                }
                Item { Layout.fillWidth: true }
                RkButton {
                    variant: "ghost"
                    text: "Copy SHA"
                    onClicked: { Repos.copy(commitDetail.c.sha || ""); root.copied("commit SHA") }
                }
                RkButton {
                    visible: (commitDetail.c.html_url || "").length > 0
                    variant: "ghost"
                    text: "GitHub ↗"
                    onClicked: Repos.openUrl(commitDetail.c.html_url)
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.spaceXs
                RkText {
                    Layout.fillWidth: true
                    text: commitDetail.c.subject || ""
                    role: "heading"
                    font.weight: Font.Bold
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                }
                RkText {
                    Layout.fillWidth: true
                    visible: (commitDetail.c.body || "").length > 0
                    text: commitDetail.c.body || ""
                    secondary: true
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                }
                RkText {
                    text: (commitDetail.c.author || "") + " · " + Fmt.ago(commitDetail.c.date, Repos.now)
                        + ((commitDetail.c.files || []).length ? " · " + commitDetail.c.files.length + " files changed" : "")
                    role: "caption"
                    muted: true
                }
            }

            Repeater {
                model: commitDetail.c.files || []
                Rectangle {
                    id: cFile
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: cFileCol.implicitHeight
                    color: Theme.bgSunken
                    radius: Theme.radius
                    border.width: Theme.borderWidth
                    border.color: Theme.border
                    clip: true

                    ColumnLayout {
                        id: cFileCol
                        width: parent.width
                        spacing: 0

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: Theme.controlHeight + Theme.spaceXs
                            color: Theme.bgInset
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Theme.panelPadding
                                anchors.rightMargin: Theme.panelPadding
                                spacing: Theme.spaceMd
                                RkBadge {
                                    text: cFile.modelData.status
                                    tone: cFile.modelData.status === "added" ? Theme.success
                                        : cFile.modelData.status === "removed" ? Theme.danger : Theme.info
                                }
                                RkText { Layout.fillWidth: true; text: cFile.modelData.filename; role: "small"; font.weight: Font.DemiBold }
                                RkText { text: "+" + cFile.modelData.additions; role: "caption"; color: Theme.success }
                                RkText { text: "-" + cFile.modelData.deletions; role: "caption"; color: Theme.danger }
                            }
                            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: Theme.borderWidth; color: Theme.border }
                        }

                        ColumnLayout {
                            visible: cFile.modelData.has_patch
                            Layout.fillWidth: true
                            spacing: 0
                            Repeater {
                                model: cFile.modelData.lines || []
                                Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: dl.implicitHeight + Theme.spaceXxs * 2
                                    color: modelData.kind === "add" ? Theme.tint(Theme.success, 0.13)
                                        : modelData.kind === "del" ? Theme.tint(Theme.danger, 0.14)
                                        : modelData.kind === "hunk" ? Theme.tint(Theme.info, 0.10)
                                        : "transparent"
                                    RkText {
                                        id: dl
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.leftMargin: Theme.spaceLg
                                        anchors.rightMargin: Theme.spaceLg
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData.text
                                        role: "small"
                                        wrapMode: Text.WrapAnywhere
                                        elide: Text.ElideNone
                                        color: modelData.kind === "add" ? Theme.success
                                            : modelData.kind === "del" ? Theme.danger
                                            : modelData.kind === "hunk" ? Theme.info
                                            : Theme.fgSecondary
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
