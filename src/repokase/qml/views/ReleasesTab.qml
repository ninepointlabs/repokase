import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Repokase
import "../components"
import "fmt.js" as Fmt

// In-repo Releases tab: view releases, Markdown notes, downloadable assets,
// and create/publish or draft new releases.
ColumnLayout {
    id: root
    spacing: Theme.spaceXl

    readonly property bool canWrite: ["ADMIN", "MAINTAIN", "WRITE"].indexOf(Detail.repo.viewer_permission) >= 0 && !Detail.repo.is_archived

    function fmtSize(bytes) {
        if (!bytes) return ""
        if (bytes >= 1024 * 1024) return (bytes / (1024 * 1024)).toFixed(1) + " MB"
        if (bytes >= 1024) return (bytes / 1024).toFixed(1) + " KB"
        return bytes + " B"
    }

    function openNewRelease() {
        relTag.text = ""
        relTarget.text = Detail.repo.default_branch || "main"
        relName.text = ""
        relBody.text = ""
        newRelDialog.draft = false
        newRelDialog.prerelease = false
        newRelDialog.generateNotes = true
        newRelDialog.show(null)
        relTag.forceActiveFocus(Qt.TabFocusReason)
    }

    onVisibleChanged: {
        if (visible && Detail.hasRepo && Releases.nodeId !== Detail.nodeId) {
            Releases.loadRepo(Detail.nodeId)
        }
    }
    Connections {
        target: Detail
        function onChanged() {
            if (root.visible && Detail.hasRepo && Releases.nodeId !== Detail.nodeId) {
                Releases.loadRepo(Detail.nodeId)
            }
        }
    }

    // Header
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.spaceMd
        ColumnLayout {
            spacing: Theme.spaceXxs
            RkText { text: "Releases"; role: "title"; font.weight: Font.DemiBold }
            RkText {
                text: (Releases.items || []).length + ((Releases.items || []).length === 1 ? " release" : " releases")
                role: "caption"
                muted: true
            }
        }
        Item { Layout.fillWidth: true }
        RkButton {
            variant: "secondary"
            text: Releases.loading ? "Refreshing…" : "Refresh"
            enabled: !Releases.loading
            onClicked: Releases.loadRepo(Detail.nodeId)
        }
        RkButton {
            visible: root.canWrite
            text: "+ New release"
            variant: "primary"
            enabled: !Releases.busy
            onClicked: root.openNewRelease()
        }
    }

    RkBusyBar { Layout.fillWidth: true; running: Releases.loading || Releases.busy }
    RkNotice { Layout.fillWidth: true; kind: "danger"; text: Releases.error }

    // Empty state
    Rectangle {
        Layout.fillWidth: true
        visible: !Releases.loading && (Releases.items || []).length === 0 && !Releases.error
        implicitHeight: emptyRel.implicitHeight + 2 * Theme.panelPadding
        color: Theme.bgSunken
        radius: Theme.radius
        border.width: Theme.borderWidth
        border.color: Theme.border
        RkText {
            id: emptyRel
            anchors.centerIn: parent
            text: "No releases published yet."
            muted: true
        }
    }

    // Release cards
    Repeater {
        model: Releases.items
        Rectangle {
            id: rCard
            required property var modelData
            required property int index
            Layout.fillWidth: true
            implicitHeight: rCol.implicitHeight
            color: Theme.bgSunken
            radius: Theme.radius
            border.width: Theme.borderWidth
            border.color: rCard.index === 0 && !rCard.modelData.draft ? Theme.tint(Theme.accent, 0.5) : Theme.border
            clip: true

            ColumnLayout {
                id: rCol
                width: parent.width
                spacing: 0

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: rHead.implicitHeight + 2 * Theme.spaceLg
                    color: Theme.bgInset
                    RowLayout {
                        id: rHead
                        anchors.fill: parent
                        anchors.margins: Theme.spaceLg
                        spacing: Theme.spaceMd

                        RkBadge { text: rCard.modelData.tag_name; tone: Theme.accent; filled: true }
                        RkText { text: rCard.modelData.name; role: "subtitle"; font.weight: Font.Bold }
                        RkBadge { visible: rCard.index === 0 && !rCard.modelData.draft && !rCard.modelData.prerelease; text: "latest"; tone: Theme.success; filled: true }
                        RkBadge { visible: !!rCard.modelData.draft; text: "draft"; tone: Theme.warning; filled: true }
                        RkBadge { visible: !!rCard.modelData.prerelease; text: "pre-release"; tone: Theme.info }
                        Item { Layout.fillWidth: true }
                        RkText {
                            text: (rCard.modelData.author ? rCard.modelData.author + " · " : "") + Fmt.ago(rCard.modelData.published_at, Repos.now)
                            role: "caption"
                            muted: true
                        }
                        RkButton {
                            visible: root.canWrite && !!rCard.modelData.draft
                            variant: "danger"
                            text: "Delete draft"
                            enabled: !Releases.busy
                            onClicked: Releases.deleteRelease(Detail.nodeId, rCard.modelData.id)
                        }
                        RkButton {
                            visible: (rCard.modelData.html_url || "").length > 0
                            variant: "ghost"
                            text: "GitHub ↗"
                            onClicked: Repos.openUrl(rCard.modelData.html_url)
                        }
                    }
                    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: Theme.borderWidth; color: Theme.border }
                }

                // Release notes
                Text {
                    visible: (rCard.modelData.body || "").length > 0
                    Layout.fillWidth: true
                    Layout.margins: Theme.panelPadding
                    text: rCard.modelData.body || ""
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

                // Assets
                ColumnLayout {
                    visible: (rCard.modelData.assets || []).length > 0
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.panelPadding
                    Layout.rightMargin: Theme.panelPadding
                    Layout.bottomMargin: Theme.panelPadding
                    spacing: Theme.spaceXs

                    Rectangle { Layout.fillWidth: true; Layout.bottomMargin: Theme.spaceXs; height: Theme.borderWidth; color: Theme.border }
                    RkText { text: "ASSETS (" + (rCard.modelData.assets || []).length + ")"; role: "caption"; muted: true; font.letterSpacing: 1 }

                    Repeater {
                        model: rCard.modelData.assets || []
                        RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.spaceMd
                            RkText { Layout.fillWidth: true; text: modelData.name; role: "small" }
                            RkText { text: root.fmtSize(modelData.size); role: "caption"; muted: true }
                            RkText {
                                visible: modelData.download_count > 0
                                text: Fmt.count(modelData.download_count) + " downloads"
                                role: "caption"
                                muted: true
                            }
                            RkButton {
                                variant: "ghost"
                                text: "Download ↗"
                                onClicked: Releases.openAsset(modelData.download_url)
                            }
                        }
                    }
                }
            }
        }
    }

    // ------------------------------------------------- New release dialog
    RkDialog {
        id: newRelDialog
        property bool draft: false
        property bool prerelease: false
        property bool generateNotes: true
        title: "New release · " + (Detail.repo.full_name || "")
        width: Math.min(parent ? parent.width - 2 * Theme.spaceHuge : 580, 42 * Theme.fontBody)

        function submit() {
            if (!relTag.text.trim().length || Releases.busy) return
            Releases.createRelease(
                Detail.nodeId, relTag.text.trim(), relTarget.text.trim(), relName.text.trim(),
                relBody.text, draft, prerelease, generateNotes
            )
            close()
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceMd
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.spaceXs
                RkText { text: "Tag"; role: "small"; muted: true }
                RkTextField { id: relTag; Layout.fillWidth: true; placeholderText: "v1.0.0"; onAccepted: newRelDialog.submit() }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.spaceXs
                RkText { text: "Target branch"; role: "small"; muted: true }
                RkTextField { id: relTarget; Layout.fillWidth: true; placeholderText: "main" }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceXs
            RkText { text: "Release title (optional)"; role: "small"; muted: true }
            RkTextField { id: relName; Layout.fillWidth: true; placeholderText: "Defaults to tag name" }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceXs
            RkText { text: "Release notes (Markdown)"; role: "small"; muted: true }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 8 * Theme.fontBody
                color: Theme.bgInset
                radius: Theme.radius
                border.width: Theme.borderWidth
                border.color: relBody.activeFocus ? Theme.focusRing : Theme.border
                Flickable {
                    anchors.fill: parent
                    anchors.margins: Theme.spaceMd
                    contentWidth: width
                    contentHeight: relBody.contentHeight
                    clip: true
                    T.TextArea {
                        id: relBody
                        width: parent.width
                        color: Theme.fg
                        selectionColor: Theme.selection
                        selectedTextColor: Theme.fg
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        wrapMode: TextEdit.Wrap
                        RkText {
                            visible: relBody.text.length === 0 && relBody.preeditText.length === 0
                            text: "What's new in this release…"
                            muted: true
                        }
                    }
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            spacing: Theme.spaceSm
            RkChip {
                text: newRelDialog.generateNotes ? "✓ Auto-generate notes" : "Auto-generate notes"
                checked: newRelDialog.generateNotes
                tone: Theme.info
                onClicked: newRelDialog.generateNotes = !newRelDialog.generateNotes
            }
            RkChip {
                text: newRelDialog.draft ? "✓ Save as draft" : "Save as draft"
                checked: newRelDialog.draft
                tone: Theme.warning
                onClicked: newRelDialog.draft = !newRelDialog.draft
            }
            RkChip {
                text: newRelDialog.prerelease ? "✓ Pre-release" : "Pre-release"
                checked: newRelDialog.prerelease
                tone: Theme.info
                onClicked: newRelDialog.prerelease = !newRelDialog.prerelease
            }
        }

        buttons: [
            RkButton { text: "Cancel"; variant: "ghost"; hint: "Esc"; onClicked: newRelDialog.close() },
            RkButton {
                text: newRelDialog.draft ? "Save draft" : "Publish release"
                variant: "primary"
                enabled: relTag.text.trim().length > 0 && !Releases.busy
                onClicked: newRelDialog.submit()
            }
        ]
    }
}
