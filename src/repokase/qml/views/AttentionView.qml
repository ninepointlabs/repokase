import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Repokase
import "../components"
import "fmt.js" as Fmt

// Calm landing screen answering "what needs my attention right now?"
// Shows summary stats, prioritized health items, and recently pushed repos.
FocusScope {
    id: root

    signal openRepo(string nodeId, string tab)
    signal openRepoItem(string nodeId, string tab, int number)
    signal openInbox()
    signal openRepositories(string healthFilter)
    signal newRepoRequested()

    property int selectedIndex: 0
    readonly property var items: Repos.attentionItems || []
    readonly property var stats: Repos.attentionStats || ({ repos: 0, security: 0, ci: 0, stalePrs: 0, openPrs: 0, openIssues: 0 })
    readonly property var recent: Repos.recentRepos || []

    function focusPrimary() {
        root.forceActiveFocus(Qt.TabFocusReason)
    }

    onItemsChanged: {
        if (selectedIndex >= items.length) selectedIndex = Math.max(0, items.length - 1)
    }

    Keys.onPressed: (e) => {
        if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return
        if (e.key === Qt.Key_J || e.key === Qt.Key_Down) {
            if (items.length > 0) selectedIndex = Math.min(items.length - 1, selectedIndex + 1)
        } else if (e.key === Qt.Key_K || e.key === Qt.Key_Up) {
            if (items.length > 0) selectedIndex = Math.max(0, selectedIndex - 1)
        } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
            if (items.length > 0 && selectedIndex >= 0 && selectedIndex < items.length) {
                const it = items[selectedIndex]
                root.openRepo(it.node_id, it.suggested_tab || "overview")
            } else if (recent.length > 0) {
                root.openRepo(recent[0].node_id, "overview")
            }
        } else if (e.key === Qt.Key_O) {
            if (items.length > 0 && selectedIndex >= 0 && selectedIndex < items.length) {
                Repos.openUrl(items[selectedIndex].url)
            }
        } else return
        e.accepted = true
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.bg
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        RkBusyBar { Layout.fillWidth: true; running: Repos.refreshing }

        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: contentCol.implicitHeight + 2 * Theme.spaceXxxl
            flickableDirection: Flickable.VerticalFlick
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            T.ScrollBar.vertical: RkScrollBar {}

            ColumnLayout {
                id: contentCol
                width: Math.min(flick.width - 2 * Theme.spaceXxxl, 64 * Theme.fontBody)
                anchors.horizontalCenter: parent.horizontalCenter
                y: Theme.spaceXxxl
                spacing: Theme.spaceXxxl

                // ------------------------------------------------ header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.spaceLg

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.spaceXs
                        RkText {
                            text: "Needs attention"
                            role: "heading"
                            font.weight: Font.Bold
                        }
                        RkText {
                            Layout.fillWidth: true
                            role: "small"
                            secondary: true
                            text: {
                                if (Repos.total === 0)
                                    return Repos.refreshing ? "Fetching your repositories…" : "No repositories synced yet."
                                if (root.items.length === 0)
                                    return "All clear across " + Repos.total + " repositories · Synced " + Fmt.agoMs(Repos.lastSynced, Repos.now)
                                return root.items.length + (root.items.length === 1 ? " repository has " : " repositories have ")
                                    + "items to review · Synced " + Fmt.agoMs(Repos.lastSynced, Repos.now)
                            }
                        }
                    }

                    RkButton {
                        text: "All repositories"
                        variant: "secondary"
                        onClicked: root.openRepositories("any")
                    }
                    RkButton {
                        text: "+ New repo"
                        variant: "primary"
                        onClicked: root.newRepoRequested()
                    }
                }

                // ------------------------------------------ notices
                RkNotice {
                    Layout.fillWidth: true
                    kind: "danger"
                    text: Repos.error
                }

                // ------------------------------------- summary strip
                GridLayout {
                    Layout.fillWidth: true
                    columns: flick.width < 760 ? 2 : 4
                    columnSpacing: Theme.spaceLg
                    rowSpacing: Theme.spaceLg

                    StatCard {
                        label: "Security alerts"
                        value: String(root.stats.security || 0)
                        sub: root.stats.security > 0 ? "Dependabot alerts open" : "No open alerts"
                        tone: root.stats.security > 0 ? Theme.danger : Theme.success
                        onClicked: root.openRepositories(root.stats.security > 0 ? "attention" : "any")
                    }
                    StatCard {
                        label: "Failing CI"
                        value: String(root.stats.ci || 0)
                        sub: root.stats.ci > 0 ? "Default branch failing" : "All checks passing"
                        tone: root.stats.ci > 0 ? Theme.danger : Theme.success
                        onClicked: root.openRepositories(root.stats.ci > 0 ? "attention" : "any")
                    }
                    StatCard {
                        label: "Stale PRs"
                        value: String(root.stats.stalePrs || 0)
                        sub: root.stats.stalePrs > 0 ? "Untouched 30+ days" : "No stale PRs"
                        tone: root.stats.stalePrs > 0 ? Theme.warning : Theme.fgSecondary
                        onClicked: root.openRepositories(root.stats.stalePrs > 0 ? "attention" : "any")
                    }
                    StatCard {
                        label: "Open PRs & issues"
                        value: String((root.stats.openPrs || 0) + (root.stats.openIssues || 0))
                        sub: (root.stats.openPrs || 0) + " PRs · " + (root.stats.openIssues || 0) + " issues"
                        tone: Theme.accent
                        onClicked: root.openRepositories("any")
                    }
                }

                // ----------------------------------- unread notifications preview
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: Inbox.unreadCount > 0
                    spacing: Theme.spaceMd

                    RowLayout {
                        Layout.fillWidth: true
                        RkText {
                            text: "UNREAD NOTIFICATIONS (" + Inbox.unreadCount + ")"
                            role: "caption"
                            muted: true
                            font.letterSpacing: 1
                        }
                        Item { Layout.fillWidth: true }
                        RkButton {
                            variant: "ghost"
                            text: "Open Inbox →"
                            onClicked: root.openInbox()
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: notifCol.implicitHeight
                        color: Theme.bgSunken
                        radius: Theme.radius
                        border.width: Theme.borderWidth
                        border.color: Theme.border
                        clip: true

                        ColumnLayout {
                            id: notifCol
                            width: parent.width
                            spacing: 0

                            Repeater {
                                model: Inbox.items.filter((n) => n.unread).slice(0, 3)
                                Item {
                                    id: nr
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    implicitHeight: nrRow.implicitHeight + 2 * Theme.spaceMd

                                    Rectangle {
                                        anchors.fill: parent
                                        color: nrMouse.containsMouse ? Theme.hoverFill : "transparent"
                                    }
                                    Rectangle {
                                        width: 3
                                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                        color: Theme.accent
                                    }
                                    Rectangle {
                                        visible: nr.index < Math.min(Inbox.unreadCount, 3) - 1
                                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                        height: Theme.borderWidth
                                        color: Theme.border
                                    }
                                    MouseArea {
                                        id: nrMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            Inbox.markRead(nr.modelData.id)
                                            const nid = Repos.nodeIdFor(nr.modelData.repo_full_name)
                                            if (nid && nr.modelData.type === "PullRequest" && nr.modelData.number > 0)
                                                root.openRepoItem(nid, "pulls", nr.modelData.number)
                                            else if (nid && nr.modelData.type === "Issue" && nr.modelData.number > 0)
                                                root.openRepoItem(nid, "issues", nr.modelData.number)
                                            else if (nid)
                                                root.openRepo(nid, "overview")
                                            else if (nr.modelData.html_url)
                                                Repos.openUrl(nr.modelData.html_url)
                                        }
                                    }
                                    RowLayout {
                                        id: nrRow
                                        anchors.fill: parent
                                        anchors.leftMargin: Theme.panelPadding + 3
                                        anchors.rightMargin: Theme.panelPadding
                                        anchors.topMargin: Theme.spaceMd
                                        anchors.bottomMargin: Theme.spaceMd
                                        spacing: Theme.spaceMd
                                        RkBadge {
                                            text: nr.modelData.type === "PullRequest" ? "PR" : nr.modelData.type === "Issue" ? "Issue" : (nr.modelData.type || "Notice")
                                            tone: nr.modelData.type === "PullRequest" ? Theme.info : Theme.success
                                            filled: true
                                        }
                                        RkText {
                                            Layout.fillWidth: true
                                            text: nr.modelData.title
                                            font.weight: Font.DemiBold
                                        }
                                        RkText {
                                            text: nr.modelData.repo_full_name + (nr.modelData.number > 0 ? " #" + nr.modelData.number : "")
                                            role: "caption"
                                            muted: true
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ----------------------------------- priority queue
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.spaceMd

                    RowLayout {
                        Layout.fillWidth: true
                        RkText {
                            text: "PRIORITY QUEUE"
                            role: "caption"
                            muted: true
                            font.letterSpacing: 1
                        }
                        Item { Layout.fillWidth: true }
                        RkButton {
                            visible: root.items.length > 0
                            variant: "ghost"
                            text: "Filter in list →"
                            onClicked: root.openRepositories("attention")
                        }
                    }

                    // All clear card
                    Rectangle {
                        Layout.fillWidth: true
                        visible: root.items.length === 0 && Repos.total > 0
                        implicitHeight: clearRow.implicitHeight + 2 * Theme.panelPadding
                        color: Theme.bgSunken
                        radius: Theme.radius
                        border.width: Theme.borderWidth
                        border.color: Theme.border

                        RowLayout {
                            id: clearRow
                            anchors.fill: parent
                            anchors.margins: Theme.panelPadding
                            spacing: Theme.spaceLg
                            RkBadge { text: "healthy"; tone: Theme.success; filled: true }
                            RkText {
                                Layout.fillWidth: true
                                text: "No security alerts, failing CI runs, stale PRs, or missing docs across your active repositories."
                                secondary: true
                                wrapMode: Text.WordWrap
                                elide: Text.ElideNone
                            }
                        }
                    }

                    // Queue rows
                    Rectangle {
                        Layout.fillWidth: true
                        visible: root.items.length > 0
                        implicitHeight: queueCol.implicitHeight
                        color: Theme.bgSunken
                        radius: Theme.radius
                        border.width: Theme.borderWidth
                        border.color: Theme.border
                        clip: true

                        ColumnLayout {
                            id: queueCol
                            width: parent.width
                            spacing: 0

                            Repeater {
                                model: root.items
                                Item {
                                    id: itemRow
                                    required property var modelData
                                    required property int index
                                    readonly property bool selected: root.selectedIndex === index && root.activeFocus
                                    readonly property bool severe: modelData.severity === "critical" || modelData.severity === "serious"
                                    Layout.fillWidth: true
                                    implicitHeight: rowBody.implicitHeight + 2 * Theme.spaceLg

                                    Rectangle {
                                        anchors.fill: parent
                                        color: itemRow.selected ? Theme.selectedFill : rowMouse.containsMouse ? Theme.hoverFill : "transparent"
                                    }
                                    Rectangle {
                                        width: 3
                                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                        color: itemRow.severe ? Theme.danger : Theme.warning
                                    }
                                    Rectangle {
                                        visible: itemRow.index < root.items.length - 1
                                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                        height: Theme.borderWidth
                                        color: Theme.border
                                    }

                                    MouseArea {
                                        id: rowMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.selectedIndex = itemRow.index
                                            root.openRepo(itemRow.modelData.node_id, itemRow.modelData.suggested_tab || "overview")
                                        }
                                    }

                                    RowLayout {
                                        id: rowBody
                                        anchors.fill: parent
                                        anchors.leftMargin: Theme.panelPadding + 3
                                        anchors.rightMargin: Theme.panelPadding
                                        anchors.topMargin: Theme.spaceLg
                                        anchors.bottomMargin: Theme.spaceLg
                                        spacing: Theme.spaceXl

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.preferredWidth: 0
                                            spacing: Theme.spaceXs

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: Theme.spaceMd
                                                RkText {
                                                    visible: itemRow.modelData.owner !== Auth.login
                                                    text: itemRow.modelData.owner + " /"
                                                    muted: true
                                                    role: "small"
                                                }
                                                RkText {
                                                    text: itemRow.modelData.name
                                                    font.weight: Font.DemiBold
                                                }
                                                RkBadge {
                                                    visible: itemRow.modelData.visibility !== "PUBLIC"
                                                    text: (itemRow.modelData.visibility || "").toLowerCase()
                                                    tone: Theme.warning
                                                }
                                                Repeater {
                                                    model: itemRow.modelData.flags
                                                    RkBadge {
                                                        required property var modelData
                                                        text: modelData.label
                                                        tone: modelData.severity === "critical" || modelData.severity === "serious"
                                                            ? Theme.danger : Theme.warning
                                                        filled: modelData.severity === "critical" || modelData.severity === "serious"
                                                    }
                                                }
                                                Item { Layout.fillWidth: true }
                                            }

                                            RkText {
                                                Layout.fillWidth: true
                                                text: itemRow.modelData.flags.map((f) => f.detail).join("  ·  ")
                                                role: "small"
                                                secondary: true
                                                wrapMode: Text.WordWrap
                                                elide: Text.ElideNone
                                            }
                                        }

                                        RowLayout {
                                            spacing: Theme.spaceSm
                                            RkButton {
                                                visible: itemRow.modelData.worst && itemRow.modelData.worst.key === "ci"
                                                text: "Actions"
                                                variant: "secondary"
                                                onClicked: root.openRepo(itemRow.modelData.node_id, "actions")
                                            }
                                            RkButton {
                                                visible: itemRow.modelData.worst && itemRow.modelData.worst.link && itemRow.modelData.worst.key === "security"
                                                text: "Alerts ↗"
                                                variant: "secondary"
                                                onClicked: Repos.openUrl(itemRow.modelData.worst.link)
                                            }
                                            RkButton {
                                                text: "Open"
                                                variant: "ghost"
                                                onClicked: root.openRepo(itemRow.modelData.node_id, "overview")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ----------------------------------- recently active
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: root.recent.length > 0
                    spacing: Theme.spaceMd

                    RowLayout {
                        Layout.fillWidth: true
                        RkText {
                            text: "RECENTLY ACTIVE"
                            role: "caption"
                            muted: true
                            font.letterSpacing: 1
                        }
                        Item { Layout.fillWidth: true }
                        RkButton {
                            variant: "ghost"
                            text: "See all " + Repos.total + " →"
                            onClicked: root.openRepositories("any")
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: flick.width < 820 ? 1 : 2
                        columnSpacing: Theme.spaceLg
                        rowSpacing: Theme.spaceLg

                        Repeater {
                            model: root.recent
                            T.AbstractButton {
                                id: recentCard
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredWidth: 0
                                implicitHeight: recentCol.implicitHeight + 2 * Theme.spaceLg
                                hoverEnabled: true
                                focusPolicy: Qt.StrongFocus
                                onClicked: root.openRepo(modelData.node_id, "overview")
                                Keys.onReturnPressed: clicked()

                                background: Rectangle {
                                    color: recentCard.hovered ? Theme.hoverFill : Theme.bgSunken
                                    radius: Theme.radius
                                    border.width: Theme.borderWidth
                                    border.color: recentCard.hovered ? Theme.borderStrong : Theme.border
                                    RkFocusFrame { shown: recentCard.activeFocus && recentCard.focusReason !== Qt.MouseFocusReason }
                                }

                                contentItem: ColumnLayout {
                                    id: recentCol
                                    spacing: Theme.spaceSm

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Theme.spaceSm
                                        RkText {
                                            visible: recentCard.modelData.owner !== Auth.login
                                            text: recentCard.modelData.owner + "/"
                                            role: "small"
                                            muted: true
                                        }
                                        RkText {
                                            Layout.fillWidth: true
                                            text: recentCard.modelData.name
                                            font.weight: Font.DemiBold
                                        }
                                        RkBadge {
                                            visible: recentCard.modelData.visibility !== "PUBLIC"
                                            text: (recentCard.modelData.visibility || "").toLowerCase()
                                            tone: Theme.warning
                                        }
                                        RkText {
                                            text: Fmt.ago(recentCard.modelData.pushed_at, Repos.now)
                                            role: "caption"
                                            muted: true
                                        }
                                    }

                                    RkText {
                                        Layout.fillWidth: true
                                        text: recentCard.modelData.description || "No description"
                                        role: "small"
                                        secondary: recentCard.modelData.description.length > 0
                                        muted: recentCard.modelData.description.length === 0
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Theme.spaceLg
                                        Row {
                                            visible: recentCard.modelData.primary_language.length > 0
                                            spacing: Theme.spaceXs
                                            Rectangle {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: Theme.spaceMd; height: width
                                                radius: Theme.radius > 0 ? width / 2 : 0
                                                color: Theme.seriesColor(recentCard.modelData.primary_language)
                                            }
                                            RkText {
                                                text: recentCard.modelData.primary_language
                                                role: "caption"
                                                secondary: true
                                            }
                                        }
                                        RkText {
                                            visible: recentCard.modelData.stargazers > 0
                                            text: "★ " + Fmt.count(recentCard.modelData.stargazers)
                                            role: "caption"
                                            muted: true
                                        }
                                        RkText {
                                            visible: recentCard.modelData.open_prs > 0
                                            text: recentCard.modelData.open_prs + " PRs"
                                            role: "caption"
                                            muted: true
                                        }
                                        RkText {
                                            visible: recentCard.modelData.open_issues > 0
                                            text: recentCard.modelData.open_issues + " issues"
                                            role: "caption"
                                            muted: true
                                        }
                                        Item { Layout.fillWidth: true }
                                    }
                                }
                                leftPadding: Theme.spaceXl
                                rightPadding: Theme.spaceXl
                                topPadding: Theme.spaceLg
                                bottomPadding: Theme.spaceLg
                            }
                        }
                    }
                }
            }
        }
    }

    component StatCard: T.AbstractButton {
        id: card
        property string label: ""
        property string value: "0"
        property string sub: ""
        property color tone: Theme.fg
        Layout.fillWidth: true
        Layout.preferredWidth: 0
        implicitHeight: statCol.implicitHeight + 2 * Theme.spaceLg
        padding: Theme.spaceLg
        hoverEnabled: true
        focusPolicy: Qt.StrongFocus
        Keys.onReturnPressed: clicked()

        background: Rectangle {
            color: card.hovered ? Theme.hoverFill : Theme.bgSunken
            radius: Theme.radius
            border.width: Theme.borderWidth
            border.color: card.hovered ? Theme.borderStrong : Theme.border
            RkFocusFrame { shown: card.activeFocus && card.focusReason !== Qt.MouseFocusReason }
        }
        contentItem: ColumnLayout {
            id: statCol
            spacing: Theme.spaceXs
            RkText { text: card.label; role: "caption"; muted: true }
            RkText { text: card.value; role: "heading"; font.weight: Font.Bold; color: card.tone }
            RkText { Layout.fillWidth: true; text: card.sub; role: "caption"; secondary: true }
        }
    }
}
