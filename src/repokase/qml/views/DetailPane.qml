import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Repokase
import "../components"
import "fmt.js" as Fmt

// Calm, scannable preview pane shown beside the repository list in Split mode.
// Keeps daily summary front-and-center; destructive actions & full README/traffic
// live in the full tabbed RepoWorkspaceView.
Rectangle {
    id: root
    property var dialogs
    property var actions
    signal copied(string what)
    signal openWorkspace(string tab)

    function focusFirst() { openWorkspaceBtn.forceActiveFocus(Qt.TabFocusReason) }

    readonly property var repo: Detail.repo
    readonly property var health: root.repo.health || { level: "unknown", flags: [] }
    readonly property var seriousFlags: (root.health.flags || []).filter((f) => f.severity !== "info")
    color: Theme.bgSunken

    function runTone(run) {
        const c = run.conclusion
        if (c === "success") return Theme.success
        if (c === "failure" || c === "timed_out" || c === "startup_failure") return Theme.danger
        if (c === "action_required") return Theme.warning
        if (c) return Theme.fgMuted
        return Theme.warning
    }
    function runLabel(run) {
        return run.conclusion ? run.conclusion.replace("_", " ") : (run.status || "").replace("_", " ")
    }
    function copy(text, what) { Repos.copy(text); copied(what) }

    Rectangle {
        anchors { top: parent.top; bottom: parent.bottom; left: parent.left }
        width: Theme.borderWidth
        color: Theme.border
    }

    RkText {
        anchors.centerIn: parent
        visible: !Detail.hasRepo
        text: "Select a repository"
        muted: true
    }

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.leftMargin: Theme.borderWidth
        visible: Detail.hasRepo
        contentHeight: body.implicitHeight + 2 * Theme.panelPadding
        contentWidth: width
        flickableDirection: Flickable.VerticalFlick
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        T.ScrollBar.vertical: RkScrollBar {}

        ColumnLayout {
            id: body
            objectName: "detailBody"
            x: Theme.panelPadding
            y: Theme.panelPadding
            width: flick.width - 2 * Theme.panelPadding
            spacing: Theme.spaceXl

            // --------------------------------------------------- title
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.spaceSm
                RkText { Layout.fillWidth: true; text: (root.repo.owner || "") + " /"; muted: true; role: "small" }
                RkText {
                    Layout.fillWidth: true
                    text: root.repo.name || ""
                    role: "heading"
                    font.weight: Font.Bold
                    wrapMode: Text.WrapAnywhere
                    elide: Text.ElideNone
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.spaceSm
                    RkBadge { text: (root.repo.visibility || "").toLowerCase(); tone: root.repo.visibility === "PUBLIC" ? Theme.fgMuted : Theme.warning }
                    RkBadge { visible: !!root.repo.is_archived; text: "archived"; tone: Theme.fgMuted }
                    RkBadge { visible: !!root.repo.is_fork; text: "fork"; tone: Theme.info }
                    RkBadge { visible: !!root.repo.is_template; text: "template"; tone: Theme.info }
                }
                RkText {
                    Layout.fillWidth: true
                    text: root.repo.description || "No description"
                    secondary: !!root.repo.description
                    muted: !root.repo.description
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                }
            }

            // -------------------------------------------- primary CTA
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.spaceSm
                RkButton {
                    id: openWorkspaceBtn
                    Layout.fillWidth: true
                    text: "Open workspace"
                    hint: "Enter"
                    variant: "primary"
                    onClicked: root.openWorkspace("overview")
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.spaceSm
                    RkButton { Layout.fillWidth: true; Layout.preferredWidth: 0; text: "HTTPS"; onClicked: root.copy(Detail.cloneUrl("https"), "HTTPS clone URL") }
                    RkButton { Layout.fillWidth: true; Layout.preferredWidth: 0; text: "SSH"; onClicked: root.copy(Detail.cloneUrl("ssh"), "SSH clone URL") }
                    RkButton { text: "GitHub ↗"; variant: "ghost"; onClicked: Repos.openUrl(Detail.link("repo")) }
                }
            }

            // -------------------------------------------------- health
            ColumnLayout {
                Layout.fillWidth: true
                visible: root.seriousFlags.length > 0
                spacing: Theme.spaceSm
                Section { title: "Attention" }
                Repeater {
                    model: root.seriousFlags
                    RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: Theme.spaceMd
                        RkBadge {
                            Layout.alignment: Qt.AlignTop
                            text: modelData.label
                            tone: modelData.severity === "critical" || modelData.severity === "serious" ? Theme.danger : Theme.warning
                            filled: modelData.severity === "critical" || modelData.severity === "serious"
                        }
                        RkText {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            text: modelData.detail
                            role: "small"
                            secondary: true
                            wrapMode: Text.WordWrap
                            elide: Text.ElideNone
                        }
                    }
                }
            }

            // --------------------------------------------------- stats
            Section { title: "Summary" }
            GridLayout {
                Layout.fillWidth: true
                columns: 4
                columnSpacing: Theme.spaceLg
                rowSpacing: Theme.spaceSm
                component Label: RkText { role: "small"; muted: true }
                component Value: RkText { Layout.fillWidth: true; Layout.preferredWidth: 0; Layout.minimumWidth: 0; role: "small" }

                Label { text: "Stars" }    Value { text: Fmt.count(root.repo.stargazers) }
                Label { text: "Forks" }    Value { text: Fmt.count(root.repo.forks) }
                Label { text: "Issues" }   Value { text: String(root.repo.open_issues ?? 0) }
                Label { text: "PRs" }      Value { text: String(root.repo.open_prs ?? 0) }
                Label { text: "Lang" }     Value { text: root.repo.primary_language || "—" }
                Label { text: "License" }  Value { text: root.repo.license_spdx && root.repo.license_spdx !== "NOASSERTION" ? root.repo.license_spdx : "None"; color: root.repo.license_spdx ? Theme.fg : Theme.warning }
                Label { text: "Branch" }   Value { text: root.repo.default_branch || "—" }
                Label { text: "Pushed" }   Value { text: Fmt.ago(root.repo.pushed_at, Repos.now) }
            }

            // ---------------------------------------------- categories
            Section { title: "Categories" }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.spaceSm
                Repeater {
                    model: Repos.categories
                    RkChip {
                        required property var modelData
                        text: modelData.name
                        showDot: true
                        tone: Theme.seriesAt(modelData.position)
                        checked: (root.repo.category_ids || []).indexOf(modelData.id) >= 0
                        onClicked: Repos.toggleCategory(Detail.nodeId, modelData.id)
                    }
                }
                RkChip {
                    text: "+ New"
                    onClicked: root.dialogs.create()
                }
            }

            // -------------------------------------------------- topics
            ColumnLayout {
                Layout.fillWidth: true
                visible: (root.repo.topics || []).length > 0
                spacing: Theme.spaceSm
                Section { title: "Topics" }
                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.spaceSm
                    Repeater {
                        model: root.repo.topics || []
                        RkBadge {
                            required property string modelData
                            text: modelData
                            tone: Theme.info
                            filled: true
                        }
                    }
                }
            }

            // -------------------------------------------- recent runs
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.spaceSm
                RowLayout {
                    Layout.fillWidth: true
                    Section { Layout.fillWidth: true; title: "Recent runs" }
                    RkButton {
                        variant: "ghost"
                        text: "Actions →"
                        onClicked: root.openWorkspace("actions")
                    }
                }
                RkText {
                    visible: !Detail.runsLoading && Detail.runs.length === 0
                    text: Detail.runsSynced ? "No workflow runs" : "Loading…"
                    role: "small"
                    muted: true
                }
                Repeater {
                    model: Detail.runs.slice(0, 3)
                    RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: Theme.spaceMd
                        RkBadge {
                            text: root.runLabel(modelData)
                            tone: root.runTone(modelData)
                            filled: true
                        }
                        RkText {
                            Layout.fillWidth: true
                            text: modelData.name + (modelData.run_number ? " #" + modelData.run_number : "")
                            role: "small"
                        }
                        RkText {
                            text: Fmt.ago(modelData.created_at, Repos.now)
                            role: "caption"
                            muted: true
                        }
                    }
                }
            }

            // Quick jump footer
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.spaceSm
                RkButton { Layout.fillWidth: true; Layout.preferredWidth: 0; variant: "ghost"; text: "Insights"; onClicked: root.openWorkspace("insights") }
                RkButton { Layout.fillWidth: true; Layout.preferredWidth: 0; variant: "ghost"; text: "Settings"; onClicked: root.openWorkspace("settings") }
            }
        }
    }

    component Section: RowLayout {
        property string title: ""
        Layout.fillWidth: true
        spacing: Theme.spaceMd
        RkText { text: parent.title.toUpperCase(); role: "caption"; muted: true; font.letterSpacing: 1 }
        Rectangle { Layout.fillWidth: true; Layout.minimumWidth: Theme.spaceXl; height: Theme.borderWidth; color: Theme.border }
    }
}
