import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Repokase
import "../components"
import "fmt.js" as Fmt

// GitHub Notifications Inbox: unread/all, participating filter, mark read,
// and direct jumps into Issues/PRs inside Repokase.
FocusScope {
    id: root
    signal openRepoItem(string nodeId, string tab, int number)
    signal allowNotificationsRequested()

    function focusPrimary() { root.forceActiveFocus(Qt.TabFocusReason) }

    function typeLabel(t) {
        if (t === "PullRequest") return "PR"
        if (t === "Issue") return "Issue"
        if (t === "Release") return "Release"
        if (t === "Discussion") return "Discussion"
        return t || "Notice"
    }
    function typeTone(t) {
        if (t === "PullRequest") return Theme.info
        if (t === "Issue") return Theme.success
        if (t === "Release") return Theme.accent
        return Theme.fgSecondary
    }
    function reasonLabel(r) {
        return (r || "").replace(/_/g, " ")
    }
    function openNotification(n) {
        if (n.unread) Inbox.markRead(n.id)
        const nid = Repos.nodeIdFor(n.repo_full_name)
        if (nid) {
            if (n.type === "PullRequest" && n.number > 0) { root.openRepoItem(nid, "pulls", n.number); return }
            if (n.type === "Issue" && n.number > 0) { root.openRepoItem(nid, "issues", n.number); return }
            root.openRepoItem(nid, "overview", 0)
            return
        }
        if (n.html_url) Repos.openUrl(n.html_url)
    }

    onVisibleChanged: {
        if (visible && !Inbox.loaded && !Inbox.loading && !Auth.needsNotificationsScope) {
            Inbox.refresh()
        }
    }

    Rectangle { anchors.fill: parent; color: Theme.bg }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        RkBusyBar { Layout.fillWidth: true; running: Inbox.loading || Inbox.busy }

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
                        RkText { text: "Inbox"; role: "heading"; font.weight: Font.Bold }
                        RkText {
                            role: "small"
                            secondary: true
                            text: Auth.needsNotificationsScope ? "Grant notifications permission to read your GitHub inbox here."
                                : Inbox.unreadCount > 0 ? Inbox.unreadCount + " unread notification" + (Inbox.unreadCount === 1 ? "" : "s")
                                : "All caught up."
                        }
                    }
                    Item { Layout.fillWidth: true }
                    RkButton {
                        visible: !Auth.needsNotificationsScope && Inbox.unreadCount > 0
                        variant: "secondary"
                        text: "Mark all read"
                        enabled: !Inbox.busy
                        onClicked: Inbox.markAllRead()
                    }
                    RkButton {
                        visible: !Auth.needsNotificationsScope
                        variant: "secondary"
                        text: Inbox.loading ? "Refreshing…" : "Refresh"
                        enabled: !Inbox.loading
                        onClicked: Inbox.refresh()
                    }
                }

                // Scope prompt for older tokens
                Rectangle {
                    Layout.fillWidth: true
                    visible: Auth.needsNotificationsScope
                    implicitHeight: scopeCol.implicitHeight + 2 * Theme.panelPadding
                    color: Theme.bgSunken
                    radius: Theme.radius
                    border.width: Theme.borderWidth
                    border.color: Theme.tint(Theme.accent, 0.6)

                    RowLayout {
                        id: scopeCol
                        anchors.fill: parent
                        anchors.margins: Theme.panelPadding
                        spacing: Theme.spaceXl
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.spaceXs
                            RkText { text: "Notifications access needed"; font.weight: Font.DemiBold }
                            RkText {
                                Layout.fillWidth: true
                                text: "Your current sign-in predates the notifications permission. Approve it once on GitHub to view and triage notifications right inside Repokase."
                                role: "small"
                                secondary: true
                                wrapMode: Text.WordWrap
                                elide: Text.ElideNone
                            }
                        }
                        RkButton {
                            text: "Allow notifications…"
                            variant: "primary"
                            onClicked: root.allowNotificationsRequested()
                        }
                    }
                }

                // Filters
                RowLayout {
                    visible: !Auth.needsNotificationsScope
                    Layout.fillWidth: true
                    spacing: Theme.spaceMd
                    RkChip {
                        text: "Unread"
                        checked: !Inbox.showAll
                        tone: Theme.accent
                        onClicked: Inbox.setShowAll(false)
                    }
                    RkChip {
                        text: "All"
                        checked: Inbox.showAll
                        tone: Theme.accent
                        onClicked: Inbox.setShowAll(true)
                    }
                    RkChip {
                        text: Inbox.participating ? "✓ Participating only" : "Participating only"
                        checked: Inbox.participating
                        tone: Theme.info
                        onClicked: Inbox.setParticipating(!Inbox.participating)
                    }
                    Item { Layout.fillWidth: true }
                }

                RkNotice { Layout.fillWidth: true; kind: "danger"; text: Inbox.error }

                // Empty state
                Rectangle {
                    Layout.fillWidth: true
                    visible: !Auth.needsNotificationsScope && !Inbox.loading && Inbox.items.length === 0 && !Inbox.error
                    implicitHeight: emptyBox.implicitHeight + 2 * Theme.panelPadding
                    color: Theme.bgSunken
                    radius: Theme.radius
                    border.width: Theme.borderWidth
                    border.color: Theme.border
                    RowLayout {
                        id: emptyBox
                        anchors.fill: parent
                        anchors.margins: Theme.panelPadding
                        spacing: Theme.spaceLg
                        RkBadge { text: "inbox zero"; tone: Theme.success; filled: true }
                        RkText {
                            Layout.fillWidth: true
                            text: Inbox.showAll ? "No notifications found." : "No unread notifications."
                            secondary: true
                        }
                    }
                }

                // List
                Rectangle {
                    Layout.fillWidth: true
                    visible: !Auth.needsNotificationsScope && Inbox.items.length > 0
                    implicitHeight: itemsCol.implicitHeight
                    color: Theme.bgSunken
                    radius: Theme.radius
                    border.width: Theme.borderWidth
                    border.color: Theme.border
                    clip: true

                    ColumnLayout {
                        id: itemsCol
                        width: parent.width
                        spacing: 0

                        Repeater {
                            model: Inbox.items
                            Item {
                                id: nRow
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                implicitHeight: nInner.implicitHeight + 2 * Theme.spaceLg

                                Rectangle {
                                    anchors.fill: parent
                                    color: nMouse.containsMouse ? Theme.hoverFill : "transparent"
                                }
                                Rectangle {
                                    visible: nRow.modelData.unread
                                    width: 3
                                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                    color: Theme.accent
                                }
                                Rectangle {
                                    visible: nRow.index < Inbox.items.length - 1
                                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                    height: Theme.borderWidth
                                    color: Theme.border
                                }

                                MouseArea {
                                    id: nMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.openNotification(nRow.modelData)
                                }

                                RowLayout {
                                    id: nInner
                                    anchors.fill: parent
                                    anchors.leftMargin: Theme.panelPadding + 3
                                    anchors.rightMargin: Theme.panelPadding
                                    anchors.topMargin: Theme.spaceLg
                                    anchors.bottomMargin: Theme.spaceLg
                                    spacing: Theme.spaceLg

                                    RkBadge {
                                        Layout.alignment: Qt.AlignTop
                                        text: root.typeLabel(nRow.modelData.type)
                                        tone: root.typeTone(nRow.modelData.type)
                                        filled: nRow.modelData.unread
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 0
                                        spacing: Theme.spaceXxs
                                        RkText {
                                            Layout.fillWidth: true
                                            text: nRow.modelData.title
                                            font.weight: nRow.modelData.unread ? Font.DemiBold : Font.Normal
                                            color: nRow.modelData.unread ? Theme.fg : Theme.fgSecondary
                                            wrapMode: Text.WordWrap
                                            elide: Text.ElideNone
                                        }
                                        RkText {
                                            Layout.fillWidth: true
                                            role: "caption"
                                            muted: true
                                            text: nRow.modelData.repo_full_name
                                                + (nRow.modelData.number > 0 ? " #" + nRow.modelData.number : "")
                                                + (nRow.modelData.reason ? " · " + root.reasonLabel(nRow.modelData.reason) : "")
                                                + " · " + Fmt.ago(nRow.modelData.updated_at, Repos.now)
                                        }
                                    }

                                    RkButton {
                                        visible: nRow.modelData.unread
                                        variant: "ghost"
                                        text: "Mark read"
                                        enabled: !Inbox.busy
                                        onClicked: Inbox.markRead(nRow.modelData.id)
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
