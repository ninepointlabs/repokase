import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Repokase
import "../components"
import "fmt.js" as Fmt

// Explore view: your Starred repositories + Global GitHub repository search
// with Star/Unstar, Fork, Clone locally, and Open terminal.
FocusScope {
    id: root
    signal openRepo(string nodeId, string tab)
    signal copied(string what)

    property string mode: "starred" // starred | search
    property string starredFilter: ""

    readonly property var filteredStarred: {
        const q = starredFilter.trim().toLowerCase()
        const all = Explore.starred || []
        if (!q) return all
        return all.filter((r) =>
            (r.full_name || "").toLowerCase().indexOf(q) >= 0
            || (r.description || "").toLowerCase().indexOf(q) >= 0
            || (r.primary_language || "").toLowerCase().indexOf(q) >= 0
        )
    }

    function focusPrimary() {
        if (mode === "search") searchField.forceActiveFocus(Qt.TabFocusReason)
        else root.forceActiveFocus(Qt.TabFocusReason)
    }

    onVisibleChanged: {
        if (visible && !Explore.starredLoaded && !Explore.starredLoading) {
            Explore.loadStarred()
        }
    }

    Rectangle { anchors.fill: parent; color: Theme.bg }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        RkBusyBar { Layout.fillWidth: true; running: Explore.starredLoading || Explore.searchLoading || Explore.busy || LocalGit.cloning }

        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: col.implicitHeight + 2 * Theme.spaceXxxl
            flickableDirection: Flickable.VerticalFlick
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            T.ScrollBar.vertical: RkScrollBar {}

            ColumnLayout {
                id: col
                width: Math.min(flick.width - 2 * Theme.spaceXxxl, 64 * Theme.fontBody)
                anchors.horizontalCenter: parent.horizontalCenter
                y: Theme.spaceXxxl
                spacing: Theme.spaceXl

                // Header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.spaceMd
                    ColumnLayout {
                        spacing: Theme.spaceXxs
                        RkText { text: "Explore"; role: "heading"; font.weight: Font.Bold }
                        RkText {
                            role: "small"
                            secondary: true
                            text: root.mode === "starred"
                                ? "Your starred repositories on GitHub."
                                : "Search across all public repositories on GitHub."
                        }
                    }
                    Item { Layout.fillWidth: true }
                    RkChip {
                        text: "Starred" + ((Explore.starred || []).length ? " (" + Explore.starred.length + ")" : "")
                        checked: root.mode === "starred"
                        tone: Theme.accent
                        onClicked: root.mode = "starred"
                    }
                    RkChip {
                        text: "Search GitHub"
                        checked: root.mode === "search"
                        tone: Theme.accent
                        onClicked: { root.mode = "search"; searchField.forceActiveFocus(Qt.TabFocusReason) }
                    }
                }

                // ============================================ STARRED
                ColumnLayout {
                    visible: root.mode === "starred"
                    Layout.fillWidth: true
                    spacing: Theme.spaceLg

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.spaceMd
                        RkTextField {
                            Layout.fillWidth: true
                            Layout.maximumWidth: 28 * Theme.fontBody
                            placeholderText: "Filter starred repositories…"
                            text: root.starredFilter
                            onTextEdited: root.starredFilter = text
                            onTextChanged: if (text === "") root.starredFilter = ""
                        }
                        Item { Layout.fillWidth: true }
                        RkButton {
                            variant: "secondary"
                            text: Explore.starredLoading ? "Refreshing…" : "Refresh"
                            enabled: !Explore.starredLoading
                            onClicked: Explore.loadStarred()
                        }
                    }

                    RkNotice { Layout.fillWidth: true; kind: "danger"; text: Explore.starredError }

                    Rectangle {
                        Layout.fillWidth: true
                        visible: !Explore.starredLoading && root.filteredStarred.length === 0 && !Explore.starredError
                        implicitHeight: emptyStar.implicitHeight + 2 * Theme.panelPadding
                        color: Theme.bgSunken
                        radius: Theme.radius
                        border.width: Theme.borderWidth
                        border.color: Theme.border
                        RkText {
                            id: emptyStar
                            anchors.centerIn: parent
                            text: root.starredFilter.length ? "No starred repositories match your filter." : "No starred repositories yet."
                            muted: true
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.spaceMd
                        Repeater {
                            model: root.filteredStarred
                            RepoCard {
                                required property var modelData
                                repo: modelData
                                showFork: false
                            }
                        }
                    }
                }

                // ====================================== SEARCH GITHUB
                ColumnLayout {
                    visible: root.mode === "search"
                    Layout.fillWidth: true
                    spacing: Theme.spaceLg

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.spaceMd
                        RkTextField {
                            id: searchField
                            Layout.fillWidth: true
                            placeholderText: "Search GitHub (e.g. hyprland language:rust, qt qml)…"
                            text: Explore.searchQuery
                            onAccepted: Explore.search(text, Explore.searchSort)
                        }
                        RkComboBox {
                            label: "Sort"
                            accentNonDefault: false
                            model: [
                                { text: "Best match", value: "" },
                                { text: "Most stars", value: "stars" },
                                { text: "Recently updated", value: "updated" },
                                { text: "Most forks", value: "forks" },
                            ]
                            current: Explore.searchSort
                            onPicked: (v) => Explore.search(searchField.text, v)
                        }
                        RkButton {
                            text: Explore.searchLoading ? "Searching…" : "Search"
                            variant: "primary"
                            enabled: searchField.text.trim().length > 0 && !Explore.searchLoading
                            onClicked: Explore.search(searchField.text, Explore.searchSort)
                        }
                    }

                    RkNotice { Layout.fillWidth: true; kind: "danger"; text: Explore.searchError }

                    RkText {
                        visible: Explore.searchTotal > 0 && !Explore.searchLoading
                        text: Fmt.count(Explore.searchTotal) + " repositories found"
                        role: "caption"
                        muted: true
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        visible: !Explore.searchLoading && (Explore.searchItems || []).length === 0 && !Explore.searchError
                        implicitHeight: emptySearch.implicitHeight + 2 * Theme.panelPadding
                        color: Theme.bgSunken
                        radius: Theme.radius
                        border.width: Theme.borderWidth
                        border.color: Theme.border
                        RkText {
                            id: emptySearch
                            anchors.centerIn: parent
                            text: Explore.searchQuery.length
                                ? "No repositories matched \"" + Explore.searchQuery + "\"."
                                : "Enter a search query and press Enter to explore repositories across GitHub."
                            muted: true
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.spaceMd
                        Repeater {
                            model: Explore.searchItems
                            RepoCard {
                                required property var modelData
                                repo: modelData
                                showFork: true
                            }
                        }
                    }
                }
            }
        }
    }

    component RepoCard: Rectangle {
        id: rc
        property var repo: ({})
        property bool showFork: false
        readonly property string localNodeId: Repos.nodeIdFor(repo.full_name || "")
        readonly property string localPath: LocalGit.localPathFor(repo.full_name || "")
        readonly property bool starred: {
            // Re-evaluate whenever Explore.starred / starChanged fires
            const _ = Explore.starred.length + (Explore.currentStarred ? 1 : 0)
            return Explore.isStarred(rc.repo.full_name || "")
        }

        Layout.fillWidth: true
        implicitHeight: rcCol.implicitHeight + 2 * Theme.panelPadding
        color: Theme.bgSunken
        radius: Theme.radius
        border.width: Theme.borderWidth
        border.color: Theme.border

        ColumnLayout {
            id: rcCol
            anchors.fill: parent
            anchors.margins: Theme.panelPadding
            spacing: Theme.spaceSm

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.spaceMd
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.spaceXxs
                    RowLayout {
                        spacing: Theme.spaceSm
                        RkText { text: (rc.repo.owner || "") + " /"; muted: true; role: "small" }
                        RkText { text: rc.repo.name || ""; font.weight: Font.Bold }
                        RkBadge { visible: !!rc.repo.is_archived; text: "archived"; tone: Theme.fgMuted }
                        RkBadge { visible: rc.localPath.length > 0; text: "cloned"; tone: Theme.success; filled: true }
                    }
                    RkText {
                        Layout.fillWidth: true
                        text: rc.repo.description || "No description"
                        role: "small"
                        secondary: !!(rc.repo.description)
                        muted: !(rc.repo.description)
                        wrapMode: Text.WordWrap
                        elide: Text.ElideNone
                    }
                }

                RowLayout {
                    spacing: Theme.spaceXs
                    RkButton {
                        visible: rc.localNodeId.length > 0
                        text: "Workspace"
                        variant: "secondary"
                        onClicked: root.openRepo(rc.localNodeId, "overview")
                    }
                    RkButton {
                        text: rc.starred ? "★ Starred" : "☆ Star"
                        variant: rc.starred ? "secondary" : "ghost"
                        enabled: !Explore.busy
                        onClicked: Explore.toggleStar(rc.repo.full_name)
                    }
                    RkButton {
                        visible: rc.showFork && rc.localNodeId.length === 0
                        text: "Fork"
                        variant: "ghost"
                        enabled: !Explore.busy
                        onClicked: Explore.forkRepo(rc.repo.full_name)
                    }
                    RkButton {
                        visible: rc.localPath.length > 0
                        text: "Terminal"
                        variant: "ghost"
                        onClicked: LocalGit.openTerminal(rc.localPath)
                    }
                    RkButton {
                        visible: rc.localPath.length === 0
                        text: LocalGit.cloning ? "Cloning…" : "Clone"
                        variant: "ghost"
                        enabled: !LocalGit.cloning
                        onClicked: LocalGit.cloneRepo(rc.repo.full_name, rc.repo.clone_https)
                    }
                    RkButton {
                        text: "GitHub ↗"
                        variant: "ghost"
                        onClicked: Repos.openUrl(rc.repo.url)
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.spaceLg
                Row {
                    visible: (rc.repo.primary_language || "").length > 0
                    spacing: Theme.spaceXs
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.spaceMd; height: width
                        radius: Theme.radius > 0 ? width / 2 : 0
                        color: Theme.seriesColor(rc.repo.primary_language || "")
                    }
                    RkText { text: rc.repo.primary_language || ""; role: "caption"; secondary: true }
                }
                RkText { text: "★ " + Fmt.count(rc.repo.stargazers || 0); role: "caption"; secondary: true }
                RkText { visible: (rc.repo.forks || 0) > 0; text: Fmt.count(rc.repo.forks) + " forks"; role: "caption"; muted: true }
                RkText { visible: (rc.repo.license_spdx || "").length > 0; text: rc.repo.license_spdx || ""; role: "caption"; muted: true }
                RkText { visible: (rc.repo.pushed_at || "").length > 0; text: "Updated " + Fmt.ago(rc.repo.pushed_at, Repos.now); role: "caption"; muted: true }
                Item { Layout.fillWidth: true }
            }
        }
    }
}
