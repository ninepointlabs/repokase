import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Repokase
import "../components"
import "fmt.js" as Fmt

// In-repo Issues tab: filterable list, full Markdown thread & comments,
// comment/close/reopen controls, and New Issue dialog.
ColumnLayout {
    id: root
    spacing: Theme.spaceLg

    property string filterText: ""
    readonly property var filteredItems: {
        const q = filterText.trim().toLowerCase()
        const all = Issues.items || []
        if (!q) return all
        return all.filter((i) =>
            (i.title || "").toLowerCase().indexOf(q) >= 0
            || ("#" + i.number).indexOf(q) >= 0
            || (i.author || "").toLowerCase().indexOf(q) >= 0
        )
    }

    function openNewIssue() {
        newTitle.text = ""
        newBody.text = ""
        newIssueDialog.pickedLabels = []
        newIssueDialog.show(null)
        newTitle.forceActiveFocus(Qt.TabFocusReason)
    }

    onVisibleChanged: {
        if (visible && Detail.hasRepo && Issues.nodeId !== Detail.nodeId) {
            Issues.loadRepo(Detail.nodeId, "")
        }
    }
    Connections {
        target: Detail
        function onChanged() {
            if (root.visible && Detail.hasRepo && Issues.nodeId !== Detail.nodeId) {
                Issues.loadRepo(Detail.nodeId, "")
            }
        }
    }

    // ==================================================== ISSUE LIST VIEW
    ColumnLayout {
        visible: Issues.selectedNumber === 0
        Layout.fillWidth: true
        spacing: Theme.spaceLg

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceMd

            RkChip {
                text: "Open"
                checked: Issues.stateFilter === "open"
                tone: Theme.success
                onClicked: Issues.setStateFilter("open")
            }
            RkChip {
                text: "Closed"
                checked: Issues.stateFilter === "closed"
                tone: Theme.info
                onClicked: Issues.setStateFilter("closed")
            }
            RkChip {
                text: "All"
                checked: Issues.stateFilter === "all"
                tone: Theme.accent
                onClicked: Issues.setStateFilter("all")
            }

            RkTextField {
                Layout.fillWidth: true
                Layout.maximumWidth: 26 * Theme.fontBody
                placeholderText: "Filter issues…"
                text: root.filterText
                onTextEdited: root.filterText = text
                onTextChanged: if (text === "") root.filterText = ""
            }

            Item { Layout.fillWidth: true }

            RkButton {
                variant: "secondary"
                text: Issues.loading ? "Refreshing…" : "Refresh"
                enabled: !Issues.loading
                onClicked: Issues.loadRepo(Detail.nodeId, "")
            }
            RkButton {
                text: "+ New issue"
                variant: "primary"
                enabled: !Detail.repo.is_archived && !Issues.busy
                onClicked: root.openNewIssue()
            }
        }

        RkBusyBar { Layout.fillWidth: true; running: Issues.loading || Issues.busy }
        RkNotice { Layout.fillWidth: true; kind: "danger"; text: Issues.error }

        Rectangle {
            Layout.fillWidth: true
            visible: !Issues.loading && root.filteredItems.length === 0 && !Issues.error
            implicitHeight: emptyLabel.implicitHeight + 2 * Theme.panelPadding
            color: Theme.bgSunken
            radius: Theme.radius
            border.width: Theme.borderWidth
            border.color: Theme.border
            RkText {
                id: emptyLabel
                anchors.centerIn: parent
                text: root.filterText.length ? "No issues match your filter."
                    : "No " + (Issues.stateFilter === "all" ? "" : Issues.stateFilter + " ") + "issues in this repository."
                muted: true
            }
        }

        Rectangle {
            Layout.fillWidth: true
            visible: root.filteredItems.length > 0
            implicitHeight: listCol.implicitHeight
            color: Theme.bgSunken
            radius: Theme.radius
            border.width: Theme.borderWidth
            border.color: Theme.border
            clip: true

            ColumnLayout {
                id: listCol
                width: parent.width
                spacing: 0

                Repeater {
                    model: root.filteredItems
                    T.AbstractButton {
                        id: issueRow
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        implicitHeight: rowInner.implicitHeight + 2 * Theme.spaceLg
                        hoverEnabled: true
                        focusPolicy: Qt.StrongFocus
                        onClicked: Issues.openIssue(Detail.nodeId, modelData.number)
                        Keys.onReturnPressed: clicked()

                        background: Rectangle {
                            color: issueRow.hovered ? Theme.hoverFill : "transparent"
                            Rectangle {
                                visible: issueRow.index < root.filteredItems.length - 1
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                height: Theme.borderWidth
                                color: Theme.border
                            }
                            RkFocusFrame { shown: issueRow.activeFocus && issueRow.focusReason !== Qt.MouseFocusReason; anchors.margins: 0 }
                        }

                        contentItem: RowLayout {
                            id: rowInner
                            spacing: Theme.spaceLg

                            Rectangle {
                                Layout.alignment: Qt.AlignTop
                                Layout.topMargin: Theme.spaceXs
                                width: Theme.spaceMd; height: width
                                radius: width / 2
                                color: issueRow.modelData.state === "open" ? Theme.success : Theme.info
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 0
                                spacing: Theme.spaceXs

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: Theme.spaceSm
                                    RkText {
                                        text: issueRow.modelData.title
                                        font.weight: Font.DemiBold
                                        wrapMode: Text.WordWrap
                                        elide: Text.ElideNone
                                    }
                                    Repeater {
                                        model: issueRow.modelData.labels || []
                                        RkBadge {
                                            required property var modelData
                                            text: modelData.name
                                            tone: modelData.color || Theme.info
                                            filled: true
                                        }
                                    }
                                }

                                RkText {
                                    Layout.fillWidth: true
                                    role: "caption"
                                    muted: true
                                    text: "#" + issueRow.modelData.number
                                        + " · opened by " + issueRow.modelData.author
                                        + " · updated " + Fmt.ago(issueRow.modelData.updated_at, Repos.now)
                                }
                            }

                            RkText {
                                visible: issueRow.modelData.comments > 0
                                text: issueRow.modelData.comments + (issueRow.modelData.comments === 1 ? " comment" : " comments")
                                role: "caption"
                                secondary: true
                            }
                        }
                        leftPadding: Theme.panelPadding
                        rightPadding: Theme.panelPadding
                        topPadding: Theme.spaceLg
                        bottomPadding: Theme.spaceLg
                    }
                }
            }
        }
    }

    // ================================================== ISSUE DETAIL VIEW
    ColumnLayout {
        id: issueDetail
        visible: Issues.selectedNumber > 0
        Layout.fillWidth: true
        spacing: Theme.spaceXl

        readonly property var cur: Issues.current || ({})
        readonly property bool isOpen: cur.state === "open"

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceMd
            RkButton {
                variant: "ghost"
                text: "← All issues"
                hint: "Esc"
                onClicked: Issues.closeIssueDetail()
            }
            RkBadge {
                text: issueDetail.isOpen ? "open" : "closed"
                tone: issueDetail.isOpen ? Theme.success : Theme.info
                filled: true
            }
            RkText {
                text: "#" + (issueDetail.cur.number || Issues.selectedNumber)
                secondary: true
            }
            Item { Layout.fillWidth: true }
            RkButton {
                visible: !Detail.repo.is_archived
                variant: "secondary"
                text: issueDetail.isOpen ? "Close issue" : "Reopen issue"
                enabled: !Issues.busy
                onClicked: Issues.setState(issueDetail.isOpen ? "closed" : "open")
            }
            RkButton {
                visible: (issueDetail.cur.html_url || "").length > 0
                variant: "ghost"
                text: "GitHub ↗"
                onClicked: Repos.openUrl(issueDetail.cur.html_url)
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceSm
            RkText {
                Layout.fillWidth: true
                text: issueDetail.cur.title || "Loading issue…"
                role: "heading"
                font.weight: Font.Bold
                wrapMode: Text.WordWrap
                elide: Text.ElideNone
            }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.spaceSm
                RkText {
                    text: (issueDetail.cur.author || "") + " opened " + Fmt.ago(issueDetail.cur.created_at, Repos.now)
                    role: "small"
                    muted: true
                }
                Repeater {
                    model: issueDetail.cur.labels || []
                    RkBadge {
                        required property var modelData
                        text: modelData.name
                        tone: modelData.color || Theme.info
                        filled: true
                    }
                }
            }
        }

        RkBusyBar { Layout.fillWidth: true; running: Issues.detailLoading || Issues.busy }
        RkNotice { Layout.fillWidth: true; kind: "danger"; text: Issues.detailError }

        // Issue description
        CommentCard {
            author: issueDetail.cur.author || ""
            timestamp: Fmt.ago(issueDetail.cur.created_at, Repos.now)
            bodyText: issueDetail.cur.body || "_No description provided._"
            accentBorder: true
        }

        // Comments
        Repeater {
            model: Issues.comments
            CommentCard {
                required property var modelData
                author: modelData.author || ""
                timestamp: Fmt.ago(modelData.created_at, Repos.now)
                bodyText: modelData.body || ""
            }
        }

        // Reply box
        Rectangle {
            Layout.fillWidth: true
            visible: !Detail.repo.is_archived
            implicitHeight: replyCol.implicitHeight + 2 * Theme.panelPadding
            color: Theme.bgSunken
            radius: Theme.radius
            border.width: Theme.borderWidth
            border.color: Theme.border

            ColumnLayout {
                id: replyCol
                anchors.fill: parent
                anchors.margins: Theme.panelPadding
                spacing: Theme.spaceMd

                RkText { text: "ADD A COMMENT"; role: "caption"; muted: true; font.letterSpacing: 1 }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: Math.max(5 * Theme.fontBody, Math.min(16 * Theme.fontBody, replyInput.contentHeight + 2 * Theme.spaceMd))
                    color: Theme.bgInset
                    radius: Theme.radius
                    border.width: Theme.borderWidth
                    border.color: replyInput.activeFocus ? Theme.focusRing : Theme.border

                    Flickable {
                        anchors.fill: parent
                        anchors.margins: Theme.spaceMd
                        contentWidth: width
                        contentHeight: replyInput.contentHeight
                        clip: true
                        T.TextArea {
                            id: replyInput
                            width: parent.width
                            color: Theme.fg
                            selectionColor: Theme.selection
                            selectedTextColor: Theme.fg
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            wrapMode: TextEdit.Wrap
                            RkText {
                                visible: replyInput.text.length === 0 && replyInput.preeditText.length === 0
                                text: "Write a comment in Markdown… (Ctrl+Enter to post)"
                                muted: true
                            }
                            Keys.onPressed: (e) => {
                                if ((e.modifiers & Qt.ControlModifier) && (e.key === Qt.Key_Return || e.key === Qt.Key_Enter)) {
                                    if (text.trim().length > 0 && !Issues.busy) {
                                        Issues.addComment(text)
                                        text = ""
                                    }
                                    e.accepted = true
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.spaceMd
                    Item { Layout.fillWidth: true }
                    RkButton {
                        text: Issues.current.state === "open" ? "Close issue" : "Reopen issue"
                        variant: "secondary"
                        enabled: !Issues.busy
                        onClicked: Issues.setState(Issues.current.state === "open" ? "closed" : "open")
                    }
                    RkButton {
                        text: Issues.busy ? Issues.busyLabel : "Comment"
                        variant: "primary"
                        hint: "Ctrl+Enter"
                        enabled: replyInput.text.trim().length > 0 && !Issues.busy
                        onClicked: {
                            Issues.addComment(replyInput.text)
                            replyInput.text = ""
                        }
                    }
                }
            }
        }
    }

    // ================================================== NEW ISSUE DIALOG
    RkDialog {
        id: newIssueDialog
        property var pickedLabels: []
        title: "New issue · " + (Detail.repo.full_name || "")
        width: Math.min(parent ? parent.width - 2 * Theme.spaceHuge : 600, 44 * Theme.fontBody)

        function toggleLabel(name) {
            const next = pickedLabels.slice()
            const i = next.indexOf(name)
            if (i >= 0) next.splice(i, 1)
            else next.push(name)
            pickedLabels = next
        }
        function submit() {
            if (!newTitle.text.trim().length || Issues.busy) return
            Issues.createIssue(Detail.nodeId, newTitle.text.trim(), newBody.text, pickedLabels)
            close()
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceXs
            RkText { text: "Title"; role: "small"; muted: true }
            RkTextField {
                id: newTitle
                Layout.fillWidth: true
                placeholderText: "Concise summary of the issue"
                onAccepted: newIssueDialog.submit()
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceXs
            RkText { text: "Description (Markdown)"; role: "small"; muted: true }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 9 * Theme.fontBody
                color: Theme.bgInset
                radius: Theme.radius
                border.width: Theme.borderWidth
                border.color: newBody.activeFocus ? Theme.focusRing : Theme.border
                Flickable {
                    anchors.fill: parent
                    anchors.margins: Theme.spaceMd
                    contentWidth: width
                    contentHeight: newBody.contentHeight
                    clip: true
                    T.TextArea {
                        id: newBody
                        width: parent.width
                        color: Theme.fg
                        selectionColor: Theme.selection
                        selectedTextColor: Theme.fg
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        wrapMode: TextEdit.Wrap
                        RkText {
                            visible: newBody.text.length === 0 && newBody.preeditText.length === 0
                            text: "Steps to reproduce, context, or proposal…"
                            muted: true
                        }
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            visible: (Issues.labels || []).length > 0
            spacing: Theme.spaceXs
            RkText { text: "Labels"; role: "small"; muted: true }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.spaceSm
                Repeater {
                    model: (Issues.labels || []).slice(0, 14)
                    RkChip {
                        required property var modelData
                        text: modelData.name
                        tone: modelData.color || Theme.info
                        checked: newIssueDialog.pickedLabels.indexOf(modelData.name) >= 0
                        onClicked: newIssueDialog.toggleLabel(modelData.name)
                    }
                }
            }
        }

        buttons: [
            RkButton { text: "Cancel"; variant: "ghost"; hint: "Esc"; onClicked: newIssueDialog.close() },
            RkButton {
                text: "Create issue"
                variant: "primary"
                enabled: newTitle.text.trim().length > 0 && !Issues.busy
                onClicked: newIssueDialog.submit()
            }
        ]
    }

    component CommentCard: Rectangle {
        id: cc
        property string author: ""
        property string timestamp: ""
        property string bodyText: ""
        property bool accentBorder: false

        Layout.fillWidth: true
        implicitHeight: ccCol.implicitHeight
        color: Theme.bgSunken
        radius: Theme.radius
        border.width: Theme.borderWidth
        border.color: cc.accentBorder ? Theme.borderStrong : Theme.border
        clip: true

        ColumnLayout {
            id: ccCol
            width: parent.width
            spacing: 0

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: Theme.controlHeight
                color: Theme.bgInset
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.panelPadding
                    anchors.rightMargin: Theme.panelPadding
                    spacing: Theme.spaceMd
                    RkText { text: cc.author; role: "small"; font.weight: Font.DemiBold }
                    RkText { text: cc.timestamp; role: "caption"; muted: true }
                    Item { Layout.fillWidth: true }
                }
                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: Theme.borderWidth
                    color: Theme.border
                }
            }

            Text {
                Layout.fillWidth: true
                Layout.margins: Theme.panelPadding
                text: cc.bodyText
                textFormat: Text.MarkdownText
                color: Theme.fg
                linkColor: Theme.accent
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                wrapMode: Text.WordWrap
                lineHeight: 1.45
                onLinkActivated: (url) => {
                    if (url.startsWith("https://") || url.startsWith("http://"))
                        Qt.openUrlExternally(url)
                }
            }
        }
    }
}
