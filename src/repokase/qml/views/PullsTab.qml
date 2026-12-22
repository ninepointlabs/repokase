import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Repokase
import "../components"
import "fmt.js" as Fmt

// In-repo Pull Requests tab: list, Conversation + Checks + Review + Merge,
// and color-coded Files Changed diff viewer.
ColumnLayout {
    id: root
    spacing: Theme.spaceLg

    property string filterText: ""
    property string subTab: "conversation" // conversation | files
    property string mergeMethod: "squash"  // squash | merge | rebase

    readonly property var filteredItems: {
        const q = filterText.trim().toLowerCase()
        const all = Pulls.items || []
        if (!q) return all
        return all.filter((p) =>
            (p.title || "").toLowerCase().indexOf(q) >= 0
            || ("#" + p.number).indexOf(q) >= 0
            || (p.author || "").toLowerCase().indexOf(q) >= 0
            || (p.head_ref || "").toLowerCase().indexOf(q) >= 0
        )
    }

    function stateTone(pr) {
        if (pr.state === "merged") return Theme.info
        if (pr.draft) return Theme.fgMuted
        if (pr.state === "open") return Theme.success
        return Theme.danger
    }
    function stateLabel(pr) {
        if (pr.state === "merged") return "merged"
        if (pr.draft && pr.state === "open") return "draft"
        return pr.state || "open"
    }
    function checkTone(c) {
        if (c.conclusion === "success") return Theme.success
        if (c.conclusion === "failure" || c.conclusion === "timed_out") return Theme.danger
        if (c.conclusion) return Theme.fgMuted
        return Theme.warning
    }

    onVisibleChanged: {
        if (visible && Detail.hasRepo && Pulls.nodeId !== Detail.nodeId) {
            Pulls.loadRepo(Detail.nodeId, "")
        }
    }
    Connections {
        target: Detail
        function onChanged() {
            if (root.visible && Detail.hasRepo && Pulls.nodeId !== Detail.nodeId) {
                Pulls.loadRepo(Detail.nodeId, "")
            }
        }
    }
    Connections {
        target: Pulls
        function onDetailChanged() {
            if (Pulls.selectedNumber === 0) root.subTab = "conversation"
        }
    }

    // ======================================================= PR LIST VIEW
    ColumnLayout {
        visible: Pulls.selectedNumber === 0
        Layout.fillWidth: true
        spacing: Theme.spaceLg

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceMd

            RkChip {
                text: "Open"
                checked: Pulls.stateFilter === "open"
                tone: Theme.success
                onClicked: Pulls.setStateFilter("open")
            }
            RkChip {
                text: "Closed"
                checked: Pulls.stateFilter === "closed"
                tone: Theme.info
                onClicked: Pulls.setStateFilter("closed")
            }
            RkChip {
                text: "All"
                checked: Pulls.stateFilter === "all"
                tone: Theme.accent
                onClicked: Pulls.setStateFilter("all")
            }

            RkTextField {
                Layout.fillWidth: true
                Layout.maximumWidth: 26 * Theme.fontBody
                placeholderText: "Filter pull requests…"
                text: root.filterText
                onTextEdited: root.filterText = text
                onTextChanged: if (text === "") root.filterText = ""
            }

            Item { Layout.fillWidth: true }

            RkButton {
                variant: "secondary"
                text: Pulls.loading ? "Refreshing…" : "Refresh"
                enabled: !Pulls.loading
                onClicked: Pulls.loadRepo(Detail.nodeId, "")
            }
            RkButton {
                variant: "ghost"
                text: "New PR ↗"
                onClicked: Repos.openUrl(Detail.link("pulls"))
            }
        }

        RkBusyBar { Layout.fillWidth: true; running: Pulls.loading || Pulls.busy }
        RkNotice { Layout.fillWidth: true; kind: "danger"; text: Pulls.error }

        Rectangle {
            Layout.fillWidth: true
            visible: !Pulls.loading && root.filteredItems.length === 0 && !Pulls.error
            implicitHeight: emptyPr.implicitHeight + 2 * Theme.panelPadding
            color: Theme.bgSunken
            radius: Theme.radius
            border.width: Theme.borderWidth
            border.color: Theme.border
            RkText {
                id: emptyPr
                anchors.centerIn: parent
                text: root.filterText.length ? "No pull requests match your filter."
                    : "No " + (Pulls.stateFilter === "all" ? "" : Pulls.stateFilter + " ") + "pull requests in this repository."
                muted: true
            }
        }

        Rectangle {
            Layout.fillWidth: true
            visible: root.filteredItems.length > 0
            implicitHeight: prListCol.implicitHeight
            color: Theme.bgSunken
            radius: Theme.radius
            border.width: Theme.borderWidth
            border.color: Theme.border
            clip: true

            ColumnLayout {
                id: prListCol
                width: parent.width
                spacing: 0

                Repeater {
                    model: root.filteredItems
                    T.AbstractButton {
                        id: prRow
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        implicitHeight: prInner.implicitHeight + 2 * Theme.spaceLg
                        hoverEnabled: true
                        focusPolicy: Qt.StrongFocus
                        onClicked: Pulls.openPull(Detail.nodeId, modelData.number)
                        Keys.onReturnPressed: clicked()

                        background: Rectangle {
                            color: prRow.hovered ? Theme.hoverFill : "transparent"
                            Rectangle {
                                visible: prRow.index < root.filteredItems.length - 1
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                height: Theme.borderWidth
                                color: Theme.border
                            }
                            RkFocusFrame { shown: prRow.activeFocus && prRow.focusReason !== Qt.MouseFocusReason; anchors.margins: 0 }
                        }

                        contentItem: RowLayout {
                            id: prInner
                            spacing: Theme.spaceLg

                            RkBadge {
                                Layout.alignment: Qt.AlignTop
                                text: root.stateLabel(prRow.modelData)
                                tone: root.stateTone(prRow.modelData)
                                filled: true
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 0
                                spacing: Theme.spaceXs

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: Theme.spaceSm
                                    RkText {
                                        text: prRow.modelData.title
                                        font.weight: Font.DemiBold
                                        wrapMode: Text.WordWrap
                                        elide: Text.ElideNone
                                    }
                                    Repeater {
                                        model: prRow.modelData.labels || []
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
                                    text: "#" + prRow.modelData.number
                                        + " · " + prRow.modelData.head_ref + " → " + prRow.modelData.base_ref
                                        + " · " + prRow.modelData.author
                                        + " · updated " + Fmt.ago(prRow.modelData.updated_at, Repos.now)
                                }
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

    // ===================================================== PR DETAIL VIEW
    ColumnLayout {
        id: prDetail
        visible: Pulls.selectedNumber > 0
        Layout.fillWidth: true
        spacing: Theme.spaceXl

        readonly property var cur: Pulls.current || ({})
        readonly property bool isOpen: cur.state === "open"

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceMd
            RkButton {
                variant: "ghost"
                text: "← All pull requests"
                hint: "Esc"
                onClicked: Pulls.closePullDetail()
            }
            RkBadge {
                text: root.stateLabel(prDetail.cur)
                tone: root.stateTone(prDetail.cur)
                filled: true
            }
            RkText { text: "#" + (prDetail.cur.number || Pulls.selectedNumber); secondary: true }
            RkText {
                visible: (prDetail.cur.head_ref || "").length > 0
                text: prDetail.cur.head_ref + " → " + prDetail.cur.base_ref
                role: "small"
                muted: true
            }
            Item { Layout.fillWidth: true }
            RkText {
                visible: prDetail.cur.changed_files > 0
                text: "+" + (prDetail.cur.additions || 0)
                role: "small"
                color: Theme.success
            }
            RkText {
                visible: prDetail.cur.changed_files > 0
                text: "-" + (prDetail.cur.deletions || 0)
                role: "small"
                color: Theme.danger
            }
            RkButton {
                visible: (prDetail.cur.html_url || "").length > 0
                variant: "ghost"
                text: "GitHub ↗"
                onClicked: Repos.openUrl(prDetail.cur.html_url)
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceSm
            RkText {
                Layout.fillWidth: true
                text: prDetail.cur.title || "Loading pull request…"
                role: "heading"
                font.weight: Font.Bold
                wrapMode: Text.WordWrap
                elide: Text.ElideNone
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.spaceMd
                RkChip {
                    text: "Conversation (" + (Pulls.timeline || []).length + ")"
                    checked: root.subTab === "conversation"
                    tone: Theme.accent
                    onClicked: root.subTab = "conversation"
                }
                RkChip {
                    text: "Files changed (" + (Pulls.files || []).length + ")"
                    checked: root.subTab === "files"
                    tone: Theme.accent
                    onClicked: root.subTab = "files"
                }
                Item { Layout.fillWidth: true }
                RkText {
                    text: (prDetail.cur.author || "") + " · " + Fmt.ago(prDetail.cur.created_at, Repos.now)
                    role: "caption"
                    muted: true
                }
            }
        }

        RkBusyBar { Layout.fillWidth: true; running: Pulls.detailLoading || Pulls.busy }
        RkNotice { Layout.fillWidth: true; kind: "danger"; text: Pulls.detailError }

        // CI checks strip
        Rectangle {
            Layout.fillWidth: true
            visible: (Pulls.checks || []).length > 0
            implicitHeight: checksFlow.implicitHeight + 2 * Theme.spaceMd
            color: Theme.bgSunken
            radius: Theme.radius
            border.width: Theme.borderWidth
            border.color: Theme.border

            Flow {
                id: checksFlow
                anchors.fill: parent
                anchors.margins: Theme.spaceMd
                spacing: Theme.spaceSm
                RkText { text: "CHECKS"; role: "caption"; muted: true; font.letterSpacing: 1; height: Theme.controlHeight * 0.7; verticalAlignment: Text.AlignVCenter }
                Repeater {
                    model: Pulls.checks
                    RkBadge {
                        required property var modelData
                        text: modelData.name + " · " + (modelData.conclusion || modelData.status || "pending")
                        tone: root.checkTone(modelData)
                        filled: modelData.conclusion === "failure" || modelData.conclusion === "timed_out"
                    }
                }
            }
        }

        // ------------------------------------------ CONVERSATION SUB-TAB
        ColumnLayout {
            visible: root.subTab === "conversation"
            Layout.fillWidth: true
            spacing: Theme.spaceXl

            // Merge bar (open PR)
            Rectangle {
                Layout.fillWidth: true
                visible: prDetail.isOpen && !Detail.repo.is_archived
                implicitHeight: mergeRow.implicitHeight + 2 * Theme.spaceLg
                color: Theme.bgSunken
                radius: Theme.radius
                border.width: Theme.borderWidth
                border.color: prDetail.cur.draft ? Theme.border : Theme.tint(Theme.success, 0.5)

                RowLayout {
                    id: mergeRow
                    anchors.fill: parent
                    anchors.margins: Theme.spaceLg
                    spacing: Theme.spaceMd

                    ColumnLayout {
                        spacing: Theme.spaceXxs
                        RkText {
                            text: prDetail.cur.draft ? "Draft pull request"
                                : prDetail.cur.mergeable === false ? "Merge conflicts must be resolved"
                                : "Ready to merge"
                            font.weight: Font.DemiBold
                        }
                        RkText {
                            text: prDetail.cur.commits ? prDetail.cur.commits + " commits · " + prDetail.cur.changed_files + " files" : ""
                            role: "caption"
                            muted: true
                        }
                    }

                    Item { Layout.fillWidth: true }

                    RkComboBox {
                        visible: !prDetail.cur.draft
                        accentNonDefault: false
                        model: [
                            { text: "Squash and merge", value: "squash" },
                            { text: "Create merge commit", value: "merge" },
                            { text: "Rebase and merge", value: "rebase" },
                        ]
                        current: root.mergeMethod
                        onPicked: (v) => root.mergeMethod = v
                    }
                    RkButton {
                        visible: !prDetail.cur.draft
                        text: Pulls.busy ? Pulls.busyLabel : "Merge"
                        variant: "primary"
                        enabled: !Pulls.busy && prDetail.cur.mergeable !== false
                        onClicked: Pulls.mergePull(root.mergeMethod, "")
                    }
                    RkButton {
                        text: "Close PR"
                        variant: "ghost"
                        enabled: !Pulls.busy
                        onClicked: Pulls.setState("closed")
                    }
                }
            }

            // Reopen bar (closed unmerged PR)
            RowLayout {
                Layout.fillWidth: true
                visible: !prDetail.isOpen && !prDetail.cur.merged && !Detail.repo.is_archived
                Item { Layout.fillWidth: true }
                RkButton {
                    text: "Reopen pull request"
                    variant: "secondary"
                    enabled: !Pulls.busy
                    onClicked: Pulls.setState("open")
                }
            }

            // PR description
            PrTimelineCard {
                author: prDetail.cur.author || ""
                timestamp: Fmt.ago(prDetail.cur.created_at, Repos.now)
                bodyText: prDetail.cur.body || "_No description provided._"
                reviewState: ""
                accentBorder: true
            }

            // Timeline comments + reviews
            Repeater {
                model: Pulls.timeline
                PrTimelineCard {
                    required property var modelData
                    author: modelData.author || ""
                    timestamp: Fmt.ago(modelData.created_at, Repos.now)
                    bodyText: modelData.body || (modelData.state === "APPROVED" ? "_Approved these changes._" : modelData.state === "CHANGES_REQUESTED" ? "_Requested changes._" : "")
                    reviewState: modelData.kind === "review" ? (modelData.state || "") : ""
                }
            }

            // Review / Comment box
            Rectangle {
                Layout.fillWidth: true
                visible: !Detail.repo.is_archived
                implicitHeight: reviewCol.implicitHeight + 2 * Theme.panelPadding
                color: Theme.bgSunken
                radius: Theme.radius
                border.width: Theme.borderWidth
                border.color: Theme.border

                ColumnLayout {
                    id: reviewCol
                    anchors.fill: parent
                    anchors.margins: Theme.panelPadding
                    spacing: Theme.spaceMd

                    RkText { text: "REVIEW OR COMMENT"; role: "caption"; muted: true; font.letterSpacing: 1 }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: Math.max(5 * Theme.fontBody, Math.min(14 * Theme.fontBody, reviewInput.contentHeight + 2 * Theme.spaceMd))
                        color: Theme.bgInset
                        radius: Theme.radius
                        border.width: Theme.borderWidth
                        border.color: reviewInput.activeFocus ? Theme.focusRing : Theme.border
                        Flickable {
                            anchors.fill: parent
                            anchors.margins: Theme.spaceMd
                            contentWidth: width
                            contentHeight: reviewInput.contentHeight
                            clip: true
                            T.TextArea {
                                id: reviewInput
                                width: parent.width
                                color: Theme.fg
                                selectionColor: Theme.selection
                                selectedTextColor: Theme.fg
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontBody
                                wrapMode: TextEdit.Wrap
                                RkText {
                                    visible: reviewInput.text.length === 0 && reviewInput.preeditText.length === 0
                                    text: "Leave a comment or review summary (Markdown)…"
                                    muted: true
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.spaceMd
                        Item { Layout.fillWidth: true }
                        RkButton {
                            visible: prDetail.isOpen
                            text: "Request changes"
                            variant: "danger"
                            enabled: reviewInput.text.trim().length > 0 && !Pulls.busy
                            onClicked: { Pulls.submitReview("REQUEST_CHANGES", reviewInput.text); reviewInput.text = "" }
                        }
                        RkButton {
                            visible: prDetail.isOpen
                            text: "Approve"
                            variant: "secondary"
                            enabled: !Pulls.busy
                            onClicked: { Pulls.submitReview("APPROVE", reviewInput.text); reviewInput.text = "" }
                        }
                        RkButton {
                            text: "Comment"
                            variant: "primary"
                            enabled: reviewInput.text.trim().length > 0 && !Pulls.busy
                            onClicked: { Pulls.addComment(reviewInput.text); reviewInput.text = "" }
                        }
                    }
                }
            }
        }

        // ------------------------------------------ FILES CHANGED SUB-TAB
        ColumnLayout {
            visible: root.subTab === "files"
            Layout.fillWidth: true
            spacing: Theme.spaceXl

            RkText {
                visible: !Pulls.detailLoading && (Pulls.files || []).length === 0
                text: "No file diffs available."
                muted: true
            }

            Repeater {
                model: Pulls.files
                Rectangle {
                    id: fileCard
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: fileCol.implicitHeight
                    color: Theme.bgSunken
                    radius: Theme.radius
                    border.width: Theme.borderWidth
                    border.color: Theme.border
                    clip: true

                    ColumnLayout {
                        id: fileCol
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
                                    text: fileCard.modelData.status
                                    tone: fileCard.modelData.status === "added" ? Theme.success
                                        : fileCard.modelData.status === "removed" ? Theme.danger : Theme.info
                                }
                                RkText {
                                    Layout.fillWidth: true
                                    text: fileCard.modelData.filename
                                    role: "small"
                                    font.weight: Font.DemiBold
                                }
                                RkText { text: "+" + fileCard.modelData.additions; role: "caption"; color: Theme.success }
                                RkText { text: "-" + fileCard.modelData.deletions; role: "caption"; color: Theme.danger }
                            }
                            Rectangle {
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                height: Theme.borderWidth
                                color: Theme.border
                            }
                        }

                        RkText {
                            visible: !fileCard.modelData.has_patch
                            Layout.margins: Theme.panelPadding
                            text: "Binary file or diff too large to display inline."
                            role: "small"
                            muted: true
                        }

                        ColumnLayout {
                            visible: fileCard.modelData.has_patch
                            Layout.fillWidth: true
                            spacing: 0
                            Repeater {
                                model: fileCard.modelData.lines || []
                                Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: diffLine.implicitHeight + Theme.spaceXxs * 2
                                    color: modelData.kind === "add" ? Theme.tint(Theme.success, 0.13)
                                        : modelData.kind === "del" ? Theme.tint(Theme.danger, 0.14)
                                        : modelData.kind === "hunk" ? Theme.tint(Theme.info, 0.10)
                                        : "transparent"
                                    RkText {
                                        id: diffLine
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

    component PrTimelineCard: Rectangle {
        id: tc
        property string author: ""
        property string timestamp: ""
        property string bodyText: ""
        property string reviewState: ""
        property bool accentBorder: false

        Layout.fillWidth: true
        implicitHeight: tcCol.implicitHeight
        color: Theme.bgSunken
        radius: Theme.radius
        border.width: Theme.borderWidth
        border.color: tc.accentBorder ? Theme.borderStrong : Theme.border
        clip: true

        ColumnLayout {
            id: tcCol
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
                    RkText { text: tc.author; role: "small"; font.weight: Font.DemiBold }
                    RkBadge {
                        visible: tc.reviewState === "APPROVED" || tc.reviewState === "CHANGES_REQUESTED"
                        text: tc.reviewState === "APPROVED" ? "approved" : "changes requested"
                        tone: tc.reviewState === "APPROVED" ? Theme.success : Theme.danger
                        filled: true
                    }
                    RkText { text: tc.timestamp; role: "caption"; muted: true }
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
                text: tc.bodyText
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
