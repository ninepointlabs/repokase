import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Repokase
import "../components"
import "fmt.js" as Fmt

// Inline GitHub Actions Run Inspector: jobs, steps, and scrollable job logs.
ColumnLayout {
    id: root
    spacing: Theme.spaceLg
    signal copied(string what)

    property string logFilter: ""
    readonly property var run: Workflows.inspectedRun || ({})
    readonly property string displayedLog: {
        const raw = Workflows.jobLog || ""
        const q = logFilter.trim().toLowerCase()
        if (!q || !raw) return raw
        return raw.split("\n").filter((line) => line.toLowerCase().indexOf(q) >= 0).join("\n")
    }

    function statusTone(item) {
        const c = item.conclusion
        if (c === "success") return Theme.success
        if (c === "failure" || c === "timed_out" || c === "startup_failure") return Theme.danger
        if (c === "action_required") return Theme.warning
        if (c) return Theme.fgMuted
        return Theme.warning
    }
    function statusIcon(item) {
        const c = item.conclusion
        if (c === "success") return "✓"
        if (c === "failure" || c === "timed_out" || c === "startup_failure") return "✗"
        if (c === "skipped" || c === "cancelled") return "–"
        return "⋯"
    }
    function statusLabel(item) {
        return item.conclusion ? item.conclusion.replace("_", " ") : (item.status || "").replace("_", " ")
    }

    // --------------------------------------------------- run header
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.spaceMd

        RkButton {
            variant: "ghost"
            text: "← All runs"
            hint: "Esc"
            onClicked: Workflows.closeInspector()
        }
        RkBadge {
            text: root.statusLabel(root.run)
            tone: root.statusTone(root.run)
            filled: true
        }
        RkText {
            text: (root.run.name || "Workflow") + (root.run.run_number ? "  #" + root.run.run_number : "")
            role: "title"
            font.weight: Font.Bold
        }
        RkText {
            text: [root.run.head_branch, root.run.event, Fmt.ago(root.run.created_at, Repos.now)].filter((x) => !!x).join(" · ")
            role: "small"
            muted: true
        }
        Item { Layout.fillWidth: true }

        RkButton {
            visible: Workflows.canRun(Detail.nodeId) && ["failure", "timed_out", "startup_failure"].indexOf(root.run.conclusion) >= 0
            text: "Re-run failed"
            variant: "secondary"
            enabled: !Workflows.busy
            onClicked: Workflows.runAction(Detail.nodeId, root.run.id, "rerun-failed")
        }
        RkButton {
            visible: Workflows.canRun(Detail.nodeId) && !!root.run.conclusion
            text: "Re-run"
            variant: "ghost"
            enabled: !Workflows.busy
            onClicked: Workflows.runAction(Detail.nodeId, root.run.id, "rerun")
        }
        RkButton {
            visible: Workflows.canRun(Detail.nodeId) && !root.run.conclusion
            text: "Cancel"
            variant: "danger"
            enabled: !Workflows.busy
            onClicked: Workflows.runAction(Detail.nodeId, root.run.id, "cancel")
        }
        RkButton {
            visible: (root.run.html_url || "").length > 0
            variant: "ghost"
            text: "GitHub ↗"
            onClicked: Repos.openUrl(root.run.html_url)
        }
    }

    RkBusyBar { Layout.fillWidth: true; running: Workflows.jobsLoading || Workflows.logLoading }
    RkNotice { Layout.fillWidth: true; kind: "danger"; text: Workflows.jobsError }

    // ------------------------------------------- jobs + log columns
    GridLayout {
        Layout.fillWidth: true
        columns: root.width >= 940 ? 2 : 1
        columnSpacing: Theme.spaceXl
        rowSpacing: Theme.spaceXl

        // Jobs & Steps
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredWidth: root.width >= 940 ? Math.floor(root.width * 0.30) : root.width
            Layout.alignment: Qt.AlignTop
            implicitHeight: jobsCol.implicitHeight
            color: Theme.bgSunken
            radius: Theme.radius
            border.width: Theme.borderWidth
            border.color: Theme.border
            clip: true

            ColumnLayout {
                id: jobsCol
                width: parent.width
                spacing: 0

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: Theme.controlHeight
                    color: Theme.bgInset
                    RkText {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.panelPadding
                        text: "JOBS (" + (Workflows.jobs || []).length + ")"
                        role: "caption"
                        muted: true
                        font.letterSpacing: 1
                    }
                    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: Theme.borderWidth; color: Theme.border }
                }

                RkText {
                    visible: !Workflows.jobsLoading && (Workflows.jobs || []).length === 0
                    Layout.margins: Theme.panelPadding
                    text: "No jobs found for this run."
                    role: "small"
                    muted: true
                }

                Repeater {
                    model: Workflows.jobs
                    ColumnLayout {
                        id: jobBlock
                        required property var modelData
                        required property int index
                        readonly property bool selected: Workflows.selectedJobId === modelData.id
                        Layout.fillWidth: true
                        spacing: 0

                        T.AbstractButton {
                            id: jobBtn
                            Layout.fillWidth: true
                            implicitHeight: jobRow.implicitHeight + 2 * Theme.spaceMd
                            hoverEnabled: true
                            onClicked: Workflows.selectJob(jobBlock.modelData.id)

                            background: Rectangle {
                                color: jobBlock.selected ? Theme.selectedFill : jobBtn.hovered ? Theme.hoverFill : "transparent"
                                Rectangle {
                                    visible: jobBlock.selected
                                    width: 2
                                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                    color: Theme.accent
                                }
                            }
                            contentItem: RowLayout {
                                id: jobRow
                                spacing: Theme.spaceMd
                                RkText {
                                    text: root.statusIcon(jobBlock.modelData)
                                    color: root.statusTone(jobBlock.modelData)
                                    font.weight: Font.Bold
                                }
                                RkText {
                                    Layout.fillWidth: true
                                    text: jobBlock.modelData.name
                                    font.weight: jobBlock.selected ? Font.DemiBold : Font.Normal
                                    color: jobBlock.selected ? Theme.accent : Theme.fg
                                }
                            }
                            leftPadding: Theme.panelPadding
                            rightPadding: Theme.panelPadding
                            topPadding: Theme.spaceMd
                            bottomPadding: Theme.spaceMd
                        }

                        // Steps for selected job
                        ColumnLayout {
                            visible: jobBlock.selected && (jobBlock.modelData.steps || []).length > 0
                            Layout.fillWidth: true
                            Layout.leftMargin: Theme.panelPadding + Theme.spaceLg
                            Layout.rightMargin: Theme.panelPadding
                            Layout.bottomMargin: Theme.spaceMd
                            spacing: Theme.spaceXs

                            Repeater {
                                model: jobBlock.modelData.steps || []
                                RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: Theme.spaceSm
                                    RkText {
                                        text: root.statusIcon(modelData)
                                        role: "caption"
                                        color: root.statusTone(modelData)
                                    }
                                    RkText {
                                        Layout.fillWidth: true
                                        text: modelData.name
                                        role: "caption"
                                        secondary: true
                                    }
                                }
                            }
                        }

                        Rectangle {
                            visible: jobBlock.index < (Workflows.jobs || []).length - 1
                            Layout.fillWidth: true
                            height: Theme.borderWidth
                            color: Theme.border
                        }
                    }
                }
            }
        }

        // Log output
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredWidth: root.width >= 940 ? Math.floor(root.width * 0.67) : root.width
            Layout.alignment: Qt.AlignTop
            implicitHeight: logCol.implicitHeight
            color: Theme.bgSunken
            radius: Theme.radius
            border.width: Theme.borderWidth
            border.color: Theme.border
            clip: true

            ColumnLayout {
                id: logCol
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

                        RkText { text: "JOB LOG"; role: "caption"; muted: true; font.letterSpacing: 1 }
                        RkTextField {
                            Layout.fillWidth: true
                            Layout.maximumWidth: 22 * Theme.fontBody
                            placeholderText: "Filter log lines…"
                            text: root.logFilter
                            onTextEdited: root.logFilter = text
                            onTextChanged: if (text === "") root.logFilter = ""
                        }
                        Item { Layout.fillWidth: true }
                        RkButton {
                            visible: Workflows.jobLog.length > 0
                            variant: "ghost"
                            text: "Copy log"
                            onClicked: { Repos.copy(Workflows.jobLog); root.copied("job log") }
                        }
                    }
                    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: Theme.borderWidth; color: Theme.border }
                }

                RkNotice { Layout.fillWidth: true; Layout.margins: Theme.panelPadding; kind: "danger"; text: Workflows.logError }

                RkText {
                    visible: !Workflows.logLoading && Workflows.jobLog.length === 0 && !Workflows.logError
                    Layout.margins: Theme.panelPadding
                    text: Workflows.selectedJobId ? "Logs are not available for this job yet." : "Select a job to view its logs."
                    role: "small"
                    muted: true
                }

                Rectangle {
                    visible: Workflows.jobLog.length > 0
                    Layout.fillWidth: true
                    implicitHeight: Math.max(16 * Theme.fontSmall, Math.min(36 * Theme.fontSmall, logEdit.contentHeight + 2 * Theme.spaceLg))
                    color: Theme.bgInset

                    Flickable {
                        id: logFlick
                        anchors.fill: parent
                        anchors.margins: Theme.spaceLg
                        contentWidth: width
                        contentHeight: logEdit.contentHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        T.ScrollBar.vertical: RkScrollBar {}

                        TextEdit {
                            id: logEdit
                            width: logFlick.width
                            text: root.displayedLog
                            readOnly: true
                            selectByMouse: true
                            color: Theme.fgSecondary
                            selectionColor: Theme.selection
                            selectedTextColor: Theme.fg
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSmall
                            wrapMode: TextEdit.WrapAnywhere
                        }
                    }
                }
            }
        }
    }
}
