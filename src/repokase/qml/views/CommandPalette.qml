import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Repokase
import "../components"

// Global quick-jump command palette (Ctrl+K).
// Searches all cached repositories plus app and workspace commands.
T.Popup {
    id: palette

    property bool inWorkspace: false
    property var restoreFocus: null
    signal repoPicked(string nodeId)
    signal commandPicked(string cmd)

    function show(restore) {
        restoreFocus = typeof restore === "function" ? restore : null
        queryField.text = ""
        rebuild()
        list.currentIndex = items.length > 0 ? 0 : -1
        open()
        queryField.forceActiveFocus(Qt.ShortcutFocusReason)
    }

    property var items: []

    function allCommands() {
        const cmds = []
        if (inWorkspace && Detail.hasRepo) {
            cmds.push({ kind: "cmd", id: "tab:overview", title: "Workspace: Overview & README", sub: Detail.repo.full_name })
            cmds.push({ kind: "cmd", id: "tab:code", title: "Workspace: Code & Commits", sub: Detail.repo.full_name })
            cmds.push({ kind: "cmd", id: "tab:issues", title: "Workspace: Issues", sub: Detail.repo.full_name })
            cmds.push({ kind: "cmd", id: "tab:pulls", title: "Workspace: Pull requests", sub: Detail.repo.full_name })
            cmds.push({ kind: "cmd", id: "tab:actions", title: "Workspace: Actions & logs", sub: Detail.repo.full_name })
            cmds.push({ kind: "cmd", id: "tab:releases", title: "Workspace: Releases", sub: Detail.repo.full_name })
            cmds.push({ kind: "cmd", id: "tab:insights", title: "Workspace: Insights & traffic", sub: Detail.repo.full_name })
            cmds.push({ kind: "cmd", id: "tab:settings", title: "Workspace: Settings & danger zone", sub: Detail.repo.full_name })
            if (LocalGit.status && LocalGit.status.exists)
                cmds.push({ kind: "cmd", id: "open-terminal", title: "Open local clone in terminal", sub: LocalGit.status.path })
            else
                cmds.push({ kind: "cmd", id: "clone-local", title: "Clone repository locally", sub: LocalGit.projectsDir })
            if (Workflows.canRun(Detail.nodeId))
                cmds.push({ kind: "cmd", id: "run-workflow", title: "Run workflow…", sub: Detail.repo.full_name })
            cmds.push({ kind: "cmd", id: "copy-https", title: "Copy HTTPS clone URL", sub: Detail.repo.full_name })
            cmds.push({ kind: "cmd", id: "copy-ssh", title: "Copy SSH clone URL", sub: Detail.repo.full_name })
            cmds.push({ kind: "cmd", id: "open-github", title: "Open current repository on GitHub", sub: Detail.repo.full_name })
        }
        cmds.push({ kind: "cmd", id: "new-repo", title: "New repository…", sub: "Create a repository on GitHub", hint: "Ctrl+N" })
        cmds.push({ kind: "cmd", id: "nav:attention", title: "Go to Needs attention", sub: "Priority queue and recent repos", hint: "Ctrl+1" })
        cmds.push({ kind: "cmd", id: "nav:inbox", title: "Go to Inbox", sub: "GitHub notifications", hint: "Ctrl+2" })
        cmds.push({ kind: "cmd", id: "nav:repos", title: "Go to Repositories", sub: "Searchable list of all repos", hint: "Ctrl+3" })
        cmds.push({ kind: "cmd", id: "nav:pulls", title: "Go to Pull requests", sub: "Cross-repo pull requests", hint: "Ctrl+4" })
        cmds.push({ kind: "cmd", id: "nav:issues", title: "Go to Issues", sub: "Cross-repo issues", hint: "Ctrl+5" })
        cmds.push({ kind: "cmd", id: "nav:explore", title: "Go to Explore (Starred & Search)", sub: "Starred repos and global GitHub search", hint: "Ctrl+6" })
        cmds.push({ kind: "cmd", id: "toggle-mode", title: Repos.repoViewMode === "workspace" ? "Switch to Split preview mode" : "Switch to Full workspace mode", sub: "Repository layout preference", hint: "Ctrl+I" })
        cmds.push({ kind: "cmd", id: "refresh", title: "Refresh from GitHub", sub: "Sync repositories and health checks", hint: "Ctrl+R" })
        cmds.push({ kind: "cmd", id: "preferences", title: "Preferences…", sub: "Startup view and layout", hint: "Ctrl+," })
        cmds.push({ kind: "cmd", id: "about", title: "About & keyboard shortcuts", sub: "All shortcuts and version info", hint: "?" })
        return cmds
    }

    function rebuild() {
        const q = queryField.text.trim().toLowerCase()
        const terms = q.length ? q.split(/\s+/) : []
        const out = []

        const repos = Repos.searchRepos(q, q.length ? 10 : 6)
        for (const r of repos) {
            out.push({
                kind: "repo",
                nodeId: r.node_id,
                title: r.full_name,
                sub: r.description || (r.primary_language ? r.primary_language : "Repository"),
                visibility: r.visibility,
                language: r.primary_language,
            })
        }

        for (const c of allCommands()) {
            const hay = (c.title + " " + (c.sub || "")).toLowerCase()
            if (!terms.length || terms.every((t) => hay.indexOf(t) >= 0))
                out.push(c)
        }
        items = out
        list.currentIndex = items.length > 0 ? 0 : -1
    }

    function activate(idx) {
        if (idx < 0 || idx >= items.length) return
        const item = items[idx]
        close()
        if (item.kind === "repo") repoPicked(item.nodeId)
        else commandPicked(item.id)
    }

    parent: T.Overlay.overlay
    x: Math.round(((parent ? parent.width : 1180) - width) / 2)
    y: Math.round(Math.min(120, (parent ? parent.height : 760) * 0.12))
    width: Math.min(parent ? parent.width - 2 * Theme.spaceHuge : 600, 44 * Theme.fontBody)
    implicitHeight: Math.min(contentCol.implicitHeight + 2 * padding, (parent ? parent.height : 760) * 0.72)
    padding: 0
    modal: true
    focus: true
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside

    onClosed: {
        if (restoreFocus) restoreFocus()
        restoreFocus = null
    }

    T.Overlay.modal: Rectangle { color: Theme.scrim }

    background: Rectangle {
        color: Theme.bgRaised
        radius: Theme.radius
        border.width: Theme.borderWidth
        border.color: Theme.focusRing
    }

    contentItem: ColumnLayout {
        id: contentCol
        spacing: 0

        Item {
            Layout.fillWidth: true
            implicitHeight: queryField.implicitHeight + 2 * Theme.spaceMd

            RkTextField {
                id: queryField
                anchors.fill: parent
                anchors.margins: Theme.spaceMd
                placeholderText: "Jump to repository or run command…"
                onTextEdited: palette.rebuild()
                onTextChanged: if (text === "") palette.rebuild()
                Keys.onEscapePressed: palette.close()
                Keys.onDownPressed: {
                    if (list.count > 0) list.currentIndex = (list.currentIndex + 1) % list.count
                }
                Keys.onUpPressed: {
                    if (list.count > 0) list.currentIndex = (list.currentIndex - 1 + list.count) % list.count
                }
                Keys.onReturnPressed: palette.activate(list.currentIndex)
                Keys.onEnterPressed: palette.activate(list.currentIndex)
                Keys.onPressed: (e) => {
                    if ((e.modifiers & Qt.ControlModifier) && e.key === Qt.Key_N) {
                        if (list.count > 0) list.currentIndex = (list.currentIndex + 1) % list.count
                        e.accepted = true
                    } else if ((e.modifiers & Qt.ControlModifier) && e.key === Qt.Key_P) {
                        if (list.count > 0) list.currentIndex = (list.currentIndex - 1 + list.count) % list.count
                        e.accepted = true
                    }
                }
            }
        }

        Rectangle { Layout.fillWidth: true; height: Theme.borderWidth; color: Theme.border }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(contentHeight, 11 * (Theme.controlHeight + Theme.spaceMd))
            clip: true
            model: palette.items
            boundsBehavior: Flickable.StopAtBounds
            highlightMoveDuration: 0
            T.ScrollBar.vertical: RkScrollBar {}

            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property bool current: ListView.isCurrentItem
                width: ListView.view.width
                height: Theme.controlHeight + Theme.spaceMd

                Rectangle {
                    anchors.fill: parent
                    color: row.current ? Theme.selectedFill : rowMouse.containsMouse ? Theme.hoverFill : "transparent"
                }
                Rectangle {
                    visible: row.current
                    width: 2
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                    color: Theme.accent
                }

                MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: list.currentIndex = row.index
                    onClicked: palette.activate(row.index)
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.panelPadding
                    anchors.rightMargin: Theme.panelPadding
                    spacing: Theme.spaceMd

                    RkBadge {
                        text: row.modelData.kind === "repo" ? "repo" : "cmd"
                        tone: row.modelData.kind === "repo" ? Theme.accent : Theme.fgMuted
                        filled: row.modelData.kind === "repo"
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        spacing: 0
                        RkText {
                            Layout.fillWidth: true
                            text: row.modelData.title
                            font.weight: row.current ? Font.DemiBold : Font.Normal
                            color: row.current ? Theme.accent : Theme.fg
                        }
                        RkText {
                            Layout.fillWidth: true
                            visible: (row.modelData.sub || "").length > 0
                            text: row.modelData.sub || ""
                            role: "caption"
                            muted: true
                        }
                    }

                    RkText {
                        visible: (row.modelData.hint || "").length > 0
                        text: row.modelData.hint || ""
                        role: "caption"
                        muted: true
                    }
                }
            }
        }

        RkText {
            Layout.fillWidth: true
            Layout.margins: Theme.panelPadding
            visible: palette.items.length === 0
            horizontalAlignment: Text.AlignHCenter
            text: "No matching repositories or commands"
            role: "small"
            muted: true
        }
    }
}
