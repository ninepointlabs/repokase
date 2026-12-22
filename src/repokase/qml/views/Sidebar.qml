import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Repokase
import "../components"

// Left navigation rail: top-level views (Attention, Repositories),
// local categories, and GitHub organizations.
Rectangle {
    id: root
    property var dialogs
    property string activeSection: "attention" // attention | repos
    property bool inWorkspace: false
    signal navigate(string section)

    color: Theme.bgSunken
    implicitWidth: Math.ceil(Math.max(22 * Theme.fontBody * 0.62 + 2 * Theme.rowPaddingX,
                            missingOrg.implicitWidth + missingOrg.Layout.leftMargin + Theme.rowPaddingX + Theme.borderWidth))

    readonly property var entries: [
        { id: 0, name: "Uncategorized", count: Repos.uncategorized, fixed: true },
    ].concat(Repos.categories.map((c) => ({ id: c.id, name: c.name, count: c.count, position: c.position, fixed: false })))

    function focusList() { list.forceActiveFocus(Qt.TabFocusReason) }
    function toggleCategoryFilter(cid) {
        Repos.list.category = Repos.list.category === cid ? -1 : cid
        root.navigate("repos")
    }
    function orgUrl(login, page) {
        return page === "people" ? "https://github.com/orgs/" + login + "/people"
            : page === "settings" ? "https://github.com/organizations/" + login + "/settings/profile"
            : "https://github.com/" + login
    }
    function toggleOrg(login) {
        Repos.list.owner = Repos.list.owner === login ? "" : login
        root.navigate("repos")
    }
    function syncIndex() {
        for (let i = 0; i < entries.length; i++) if (entries[i].id === Repos.list.category) { list.currentIndex = i; return }
        list.currentIndex = -1
    }
    onEntriesChanged: Qt.callLater(syncIndex)
    Connections { target: Repos.list; function onChanged() { root.syncIndex() } }

    Rectangle {
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
        width: Theme.borderWidth
        color: Theme.border
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.rightMargin: Theme.borderWidth
        spacing: 0

        // -------------------------------------------------------- views
        RkText {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.rowPaddingX
            Layout.rightMargin: Theme.rowPaddingX
            Layout.topMargin: Theme.spaceLg
            Layout.bottomMargin: Theme.spaceSm
            text: "VIEWS"
            role: "caption"
            muted: true
            font.letterSpacing: 1
        }

        NavRow {
            label: "Needs attention"
            active: !root.inWorkspace && root.activeSection === "attention"
            badgeText: Repos.attentionItems.length > 0 ? String(Repos.attentionItems.length) : ""
            badgeTone: (Repos.attentionStats.security > 0 || Repos.attentionStats.ci > 0) ? Theme.danger : Theme.warning
            onClicked: root.navigate("attention")
        }
        NavRow {
            label: "Inbox"
            active: !root.inWorkspace && root.activeSection === "inbox"
            badgeText: Inbox.unreadCount > 0 ? String(Inbox.unreadCount) : ""
            badgeTone: Theme.accent
            onClicked: root.navigate("inbox")
        }
        NavRow {
            label: "Repositories"
            active: !root.inWorkspace && root.activeSection === "repos" && Repos.list.category === -1 && Repos.list.owner === ""
            countText: String(Repos.total)
            onClicked: {
                Repos.list.category = -1
                Repos.list.owner = ""
                root.navigate("repos")
            }
        }
        NavRow {
            label: "Pull requests"
            active: !root.inWorkspace && root.activeSection === "pulls"
            countText: Repos.attentionStats.openPrs > 0 ? String(Repos.attentionStats.openPrs) : ""
            onClicked: root.navigate("pulls")
        }
        NavRow {
            label: "Issues"
            active: !root.inWorkspace && root.activeSection === "issues"
            countText: Repos.attentionStats.openIssues > 0 ? String(Repos.attentionStats.openIssues) : ""
            onClicked: root.navigate("issues")
        }
        NavRow {
            label: "Explore"
            active: !root.inWorkspace && root.activeSection === "explore"
            onClicked: root.navigate("explore")
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: Theme.spaceMd
            implicitHeight: Theme.borderWidth
            color: Theme.border
        }

        // --------------------------------------------------- categories
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.rowPaddingX
            Layout.rightMargin: Theme.spaceSm
            Layout.topMargin: Theme.spaceMd
            Layout.bottomMargin: Theme.spaceXs
            RkText { Layout.fillWidth: true; text: "CATEGORIES"; role: "caption"; muted: true; font.letterSpacing: 1 }
            RkButton {
                variant: "ghost"
                text: "+"
                implicitWidth: Theme.controlHeight
                focusPolicy: Qt.TabFocus
                onClicked: root.dialogs.create(root.focusList)
                Accessible.name: "New category"
            }
        }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            activeFocusOnTab: true
            model: root.entries
            keyNavigationEnabled: true
            boundsBehavior: Flickable.StopAtBounds
            highlightMoveDuration: 0
            T.ScrollBar.vertical: RkScrollBar {}

            function current() { return currentIndex >= 0 ? root.entries[currentIndex] : null }

            Keys.onPressed: (e) => {
                const c = current()
                if ((e.key === Qt.Key_Up || e.key === Qt.Key_Down) && (e.modifiers & Qt.AltModifier)) {
                    if (c && !c.fixed) Repos.moveCategory(c.id, e.key === Qt.Key_Up ? -1 : 1)
                } else if (e.key === Qt.Key_J) {
                    incrementCurrentIndex()
                } else if (e.key === Qt.Key_K) {
                    decrementCurrentIndex()
                } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) {
                    if (c) root.toggleCategoryFilter(c.id)
                } else if (e.key === Qt.Key_N) {
                    root.dialogs.create(root.focusList)
                } else if (e.key === Qt.Key_F2) {
                    if (c && !c.fixed) root.dialogs.rename(c.id, c.name, root.focusList)
                } else if (e.key === Qt.Key_Delete) {
                    if (c && !c.fixed) root.dialogs.remove(c.id, c.name, c.count, root.focusList)
                } else return
                e.accepted = true
            }

            delegate: Item {
                id: entry
                required property var modelData
                required property int index
                readonly property bool active: !root.inWorkspace && root.activeSection === "repos" && Repos.list.category === modelData.id
                width: ListView.view.width
                height: Theme.controlHeight

                Rectangle {
                    anchors.fill: parent
                    color: entry.active ? Theme.selectedFill : mouse.containsMouse ? Theme.hoverFill : "transparent"
                }
                Rectangle {
                    visible: entry.active
                    width: 2
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                    color: Theme.accent
                }
                RkFocusFrame { shown: list.activeFocus && entry.ListView.isCurrentItem; anchors.margins: 0 }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.rowPaddingX
                    anchors.rightMargin: Theme.rowPaddingX
                    spacing: Theme.spaceMd
                    RkText {
                        visible: !entry.modelData.fixed
                        Layout.preferredWidth: Theme.fontCaption
                        text: entry.modelData.position < 9 ? String(entry.modelData.position + 1) : ""
                        role: "caption"
                        muted: true
                    }
                    Rectangle {
                        visible: !entry.modelData.fixed
                        width: Theme.spaceMd; height: width
                        radius: Theme.radius > 0 ? width / 2 : 0
                        color: Theme.seriesAt(entry.modelData.position || 0)
                    }
                    RkText {
                        Layout.fillWidth: true
                        text: entry.modelData.name
                        color: entry.active ? Theme.accent : Theme.fg
                        font.italic: entry.modelData.id === 0
                    }
                    RkText {
                        text: entry.modelData.count
                        role: "small"
                        muted: true
                    }
                }

                MouseArea {
                    id: mouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: (m) => {
                        list.currentIndex = entry.index
                        root.toggleCategoryFilter(entry.modelData.id)
                    }
                    onDoubleClicked: if (!entry.modelData.fixed) root.dialogs.rename(entry.modelData.id, entry.modelData.name, root.focusList)
                }
            }
        }

        // ------------------------------------------------ organizations
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: Theme.borderWidth
            color: Theme.border
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.rowPaddingX
            Layout.rightMargin: Theme.spaceSm
            Layout.topMargin: Theme.spaceMd
            Layout.bottomMargin: Theme.spaceXs
            RkText { Layout.fillWidth: true; text: "ORGANIZATIONS"; role: "caption"; muted: true; font.letterSpacing: 1 }
            RkButton {
                variant: "ghost"
                text: "+"
                implicitWidth: Theme.controlHeight
                focusPolicy: Qt.TabFocus
                onClicked: Repos.openUrl("https://github.com/account/organizations/new")
                Accessible.name: "New organization on GitHub"
            }
        }

        ListView {
            id: orgList
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(count, 5) * Theme.controlHeight
            visible: count > 0
            clip: true
            activeFocusOnTab: true
            model: Repos.organizations
            keyNavigationEnabled: true
            boundsBehavior: Flickable.StopAtBounds
            highlightMoveDuration: 0
            T.ScrollBar.vertical: RkScrollBar {}

            function current() { return currentIndex >= 0 ? Repos.organizations[currentIndex] : null }

            Keys.onPressed: (e) => {
                const c = current()
                if (e.key === Qt.Key_J) incrementCurrentIndex()
                else if (e.key === Qt.Key_K) decrementCurrentIndex()
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { if (c) root.toggleOrg(c.login) }
                else if (e.key === Qt.Key_O) { if (c) Repos.openUrl(root.orgUrl(c.login)) }
                else return
                e.accepted = true
            }

            delegate: Item {
                id: org
                required property var modelData
                required property int index
                readonly property bool active: !root.inWorkspace && root.activeSection === "repos" && Repos.list.owner === modelData.login
                width: ListView.view.width
                height: Theme.controlHeight

                Rectangle {
                    anchors.fill: parent
                    color: org.active ? Theme.selectedFill : orgMouse.containsMouse ? Theme.hoverFill : "transparent"
                }
                Rectangle {
                    visible: org.active
                    width: 2
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                    color: Theme.accent
                }
                RkFocusFrame { shown: orgList.activeFocus && org.ListView.isCurrentItem; anchors.margins: 0 }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.rowPaddingX
                    anchors.rightMargin: Theme.rowPaddingX
                    spacing: Theme.spaceMd
                    RkText {
                        Layout.fillWidth: true
                        text: org.modelData.login
                        color: org.active ? Theme.accent : Theme.fg
                    }
                    RkText { text: org.modelData.count; role: "small"; muted: true }
                }

                MouseArea {
                    id: orgMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { orgList.currentIndex = org.index; root.toggleOrg(org.modelData.login) }
                }
            }
        }

        Flow {
            id: orgLinks
            readonly property string login: Repos.organizations.some((o) => o.login === Repos.list.owner) ? Repos.list.owner : ""
            Layout.fillWidth: true
            Layout.leftMargin: Theme.rowPaddingX
            Layout.rightMargin: Theme.rowPaddingX
            Layout.topMargin: Theme.spaceXs
            visible: login.length > 0
            spacing: Theme.spaceXs
            RkButton { text: "GitHub ↗"; variant: "ghost"; onClicked: Repos.openUrl(root.orgUrl(orgLinks.login)) }
            RkButton { text: "People ↗"; variant: "ghost"; onClicked: Repos.openUrl(root.orgUrl(orgLinks.login, "people")) }
            RkButton { text: "Settings ↗"; variant: "ghost"; onClicked: Repos.openUrl(root.orgUrl(orgLinks.login, "settings")) }
        }

        RkButton {
            id: missingOrg
            Layout.leftMargin: Theme.rowPaddingX - Theme.spaceSm
            Layout.topMargin: Theme.spaceXs
            Layout.bottomMargin: Theme.spaceMd
            variant: "ghost"
            text: "Missing an organization?"
            onClicked: Repos.openUrl(Auth.appAccessUrl)
            Accessible.description: "Opens GitHub's page for granting Repokase access to your organizations"
        }
    }

    component NavRow: T.AbstractButton {
        id: nr
        property string label: ""
        property bool active: false
        property string countText: ""
        property string badgeText: ""
        property color badgeTone: Theme.accent

        Layout.fillWidth: true
        implicitHeight: Theme.controlHeight
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Keys.onReturnPressed: clicked()

        background: Item {
            Rectangle {
                anchors.fill: parent
                color: nr.active ? Theme.selectedFill : nr.hovered ? Theme.hoverFill : "transparent"
            }
            Rectangle {
                visible: nr.active
                width: 2
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                color: Theme.accent
            }
            RkFocusFrame { shown: nr.activeFocus && nr.focusReason !== Qt.MouseFocusReason; anchors.margins: 0 }
        }
        contentItem: RowLayout {
            spacing: Theme.spaceMd
            RkText {
                Layout.fillWidth: true
                text: nr.label
                color: nr.active ? Theme.accent : Theme.fg
                font.weight: nr.active ? Font.DemiBold : Font.Normal
            }
            RkBadge {
                visible: nr.badgeText.length > 0
                text: nr.badgeText
                tone: nr.badgeTone
                filled: true
            }
            RkText {
                visible: nr.countText.length > 0 && nr.badgeText.length === 0
                text: nr.countText
                role: "small"
                muted: true
            }
        }
        leftPadding: Theme.rowPaddingX
        rightPadding: Theme.rowPaddingX
    }
}
