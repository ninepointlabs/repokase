import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Repokase
import "../components"
import "fmt.js" as Fmt

// Cross-repo Pull Requests or Issues view (like GitHub's global /pulls and /issues).
// Clicking any item jumps directly into that repo's workspace opened to that item.
FocusScope {
    id: root
    property string mode: "pulls" // pulls | issues
    signal openRepoItem(string nodeId, string tab, int number)

    readonly property bool isPr: mode === "pulls"
    readonly property var items: isPr ? Pulls.globalItems : Issues.globalItems
    readonly property bool loading: isPr ? Pulls.globalLoading : Issues.globalLoading
    readonly property string error: isPr ? Pulls.globalError : Issues.globalError
    readonly property string activeFilter: isPr ? Pulls.globalFilter : Issues.globalFilter
    readonly property string activeState: isPr ? Pulls.globalState : Issues.globalState

    function focusPrimary() { root.forceActiveFocus(Qt.TabFocusReason) }
    function reload(filterKind, state) {
        if (isPr) Pulls.loadGlobal(filterKind || "", state || "")
        else Issues.loadGlobal(filterKind || "", state || "")
    }
    function openItem(item) {
        const nid = Repos.nodeIdFor(item.repo_full_name)
        if (nid && item.number > 0) {
            root.openRepoItem(nid, isPr ? "pulls" : "issues", item.number)
        } else if (item.html_url) {
            Repos.openUrl(item.html_url)
        }
    }

    onVisibleChanged: {
        if (visible && items.length === 0 && !loading) reload("", "")
    }

    Rectangle { anchors.fill: parent; color: Theme.bg }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        RkBusyBar { Layout.fillWidth: true; running: root.loading }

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
                        RkText { text: root.isPr ? "Pull requests" : "Issues"; role: "heading"; font.weight: Font.Bold }
                        RkText {
                            role: "small"
                            secondary: true
                            text: root.isPr
                                ? "Cross-repository pull requests waiting on you or created by you."
                                : "Cross-repository issues you're involved in, assigned to, or created."
                        }
                    }
                    Item { Layout.fillWidth: true }
                    RkButton {
                        variant: "secondary"
                        text: root.loading ? "Refreshing…" : "Refresh"
                        enabled: !root.loading
                        onClicked: root.reload("", "")
                    }
                }

                // Filters
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.spaceSm

                    Repeater {
                        model: root.isPr
                            ? [{ label: "Review requested", val: "review" }, { label: "Created", val: "created" }, { label: "Involved", val: "involved" }]
                            : [{ label: "Involved", val: "involved" }, { label: "Assigned", val: "assigned" }, { label: "Created", val: "created" }, { label: "Mentioned", val: "mentioned" }]
                        RkChip {
                            required property var modelData
                            text: modelData.label
                            checked: root.activeFilter === modelData.val
                            tone: Theme.accent
                            onClicked: root.reload(modelData.val, "")
                        }
                    }

                    Item { Layout.fillWidth: true }

                    RkChip {
                        text: "Open"
                        checked: root.activeState === "open"
                        tone: Theme.success
                        onClicked: root.reload("", "open")
                    }
                    RkChip {
                        text: "Closed"
                        checked: root.activeState === "closed"
                        tone: Theme.info
                        onClicked: root.reload("", "closed")
                    }
                }

                RkNotice { Layout.fillWidth: true; kind: "danger"; text: root.error }

                // Empty
                Rectangle {
                    Layout.fillWidth: true
                    visible: !root.loading && root.items.length === 0 && !root.error
                    implicitHeight: emptyTxt.implicitHeight + 2 * Theme.panelPadding
                    color: Theme.bgSunken
                    radius: Theme.radius
                    border.width: Theme.borderWidth
                    border.color: Theme.border
                    RkText {
                        id: emptyTxt
                        anchors.centerIn: parent
                        text: "No matching " + root.activeState + (root.isPr ? " pull requests." : " issues.")
                        muted: true
                    }
                }

                // Items
                Rectangle {
                    Layout.fillWidth: true
                    visible: root.items.length > 0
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
                            model: root.items
                            T.AbstractButton {
                                id: row
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                implicitHeight: rowBody.implicitHeight + 2 * Theme.spaceLg
                                hoverEnabled: true
                                focusPolicy: Qt.StrongFocus
                                onClicked: root.openItem(modelData)
                                Keys.onReturnPressed: clicked()

                                background: Rectangle {
                                    color: row.hovered ? Theme.hoverFill : "transparent"
                                    Rectangle {
                                        visible: row.index < root.items.length - 1
                                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                        height: Theme.borderWidth
                                        color: Theme.border
                                    }
                                    RkFocusFrame { shown: row.activeFocus && row.focusReason !== Qt.MouseFocusReason; anchors.margins: 0 }
                                }

                                contentItem: RowLayout {
                                    id: rowBody
                                    spacing: Theme.spaceLg

                                    RkBadge {
                                        Layout.alignment: Qt.AlignTop
                                        text: row.modelData.draft ? "draft" : row.modelData.state
                                        tone: row.modelData.draft ? Theme.fgMuted
                                            : row.modelData.state === "open" ? Theme.success : Theme.info
                                        filled: true
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 0
                                        spacing: Theme.spaceXxs
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: Theme.spaceSm
                                            RkText {
                                                text: row.modelData.title
                                                font.weight: Font.DemiBold
                                                wrapMode: Text.WordWrap
                                                elide: Text.ElideNone
                                            }
                                            Repeater {
                                                model: row.modelData.labels || []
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
                                            text: row.modelData.repo_full_name + " #" + row.modelData.number
                                                + " · " + row.modelData.author
                                                + " · updated " + Fmt.ago(row.modelData.updated_at, Repos.now)
                                        }
                                    }

                                    RkText {
                                        visible: row.modelData.comments > 0
                                        text: row.modelData.comments + " comments"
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
        }
    }
}
