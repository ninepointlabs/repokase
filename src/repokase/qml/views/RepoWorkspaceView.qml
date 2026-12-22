import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Repokase
import "../components"
import "fmt.js" as Fmt

// Full-window tabbed workspace for a single repository:
//   Overview | Code | Issues | Pull requests | Actions | Releases | Insights | Settings
FocusScope {
    id: root

    property var dialogs
    property var actions
    property string activeTab: "overview" // overview | code | issues | pulls | actions | releases | insights | settings
    property string backLabel: "Repositories"
    signal copied(string what)
    signal back()

    readonly property var repo: Detail.repo
    readonly property var health: root.repo.health || { level: "unknown", flags: [] }
    readonly property bool ciFailing: (root.health.flags || []).some((f) => f.key === "ci")
    readonly property int issueCount: (root.health.flags || []).filter((f) => f.severity !== "info").length
    readonly property var localStatus: LocalGit.status || ({ exists: false, path: "", branch: "", dirty: false })

    function focusPrimary() { root.forceActiveFocus(Qt.TabFocusReason) }
    function openWorkflow() {
        if (Detail.hasRepo && Workflows.canRun(Detail.nodeId)) workflowDialog.start(Detail.nodeId)
    }

    function handleBack() {
        if (activeTab === "code" && Code.hasFile) { Code.closeFile(); return }
        if (activeTab === "code" && Code.hasCommit) { Code.closeCommit(); return }
        if (activeTab === "issues" && Issues.selectedNumber > 0) { Issues.closeIssueDetail(); return }
        if (activeTab === "pulls" && Pulls.selectedNumber > 0) { Pulls.closePullDetail(); return }
        if (activeTab === "actions" && Workflows.inspecting) { Workflows.closeInspector(); return }
        root.back()
    }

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

    // Switch tabs with 1-8, Esc backs out of detail/workspace, o opens on GitHub, c copies HTTPS URL.
    Keys.onPressed: (e) => {
        if (e.key === Qt.Key_Escape) { root.handleBack(); e.accepted = true; return }
        if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return
        if (e.key === Qt.Key_1) root.activeTab = "overview"
        else if (e.key === Qt.Key_2) root.activeTab = "code"
        else if (e.key === Qt.Key_3) root.activeTab = "issues"
        else if (e.key === Qt.Key_4) root.activeTab = "pulls"
        else if (e.key === Qt.Key_5) root.activeTab = "actions"
        else if (e.key === Qt.Key_6) root.activeTab = "releases"
        else if (e.key === Qt.Key_7) root.activeTab = "insights"
        else if (e.key === Qt.Key_8) root.activeTab = "settings"
        else if (e.key === Qt.Key_O && Detail.hasRepo) Repos.openUrl(Detail.link("repo"))
        else if (e.key === Qt.Key_C && Detail.hasRepo) root.copy(Detail.cloneUrl("https"), "HTTPS clone URL")
        else if (e.key === Qt.Key_E && Detail.hasRepo) root.actions.editDescription(Detail.nodeId)
        else return
        e.accepted = true
    }

    Rectangle { anchors.fill: parent; color: Theme.bg }

    RkText {
        anchors.centerIn: parent
        visible: !Detail.hasRepo
        text: "Select a repository"
        muted: true
    }

    ColumnLayout {
        anchors.fill: parent
        visible: Detail.hasRepo
        spacing: 0

        // --------------------------------------------------- repo header
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: headerCol.implicitHeight + Theme.spaceLg
            color: Theme.bgSunken

            ColumnLayout {
                id: headerCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: Theme.panelPadding
                anchors.rightMargin: Theme.panelPadding
                anchors.topMargin: Theme.spaceLg
                spacing: Theme.spaceMd

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.spaceMd

                    RkButton {
                        variant: "ghost"
                        text: "← " + root.backLabel
                        hint: "Esc"
                        onClicked: root.back()
                    }
                    RkText { text: "/"; muted: true; role: "small" }
                    RkText {
                        text: (root.repo.owner || "") + " /"
                        secondary: true
                        role: "subtitle"
                    }
                    RkText {
                        text: root.repo.name || ""
                        role: "title"
                        font.weight: Font.Bold
                    }
                    RkBadge {
                        text: (root.repo.visibility || "").toLowerCase()
                        tone: root.repo.visibility === "PUBLIC" ? Theme.fgMuted : Theme.warning
                    }
                    RkBadge { visible: !!root.repo.is_archived; text: "archived"; tone: Theme.fgMuted }
                    RkBadge { visible: !!root.repo.is_fork; text: "fork"; tone: Theme.info }
                    RkBadge { visible: !!root.repo.is_template; text: "template"; tone: Theme.info }
                    RkBadge {
                        visible: !!root.localStatus.exists && root.width >= 960
                        text: "local: " + (root.localStatus.branch || "git") + (root.localStatus.dirty ? " ●" : " ✓")
                        tone: root.localStatus.dirty ? Theme.warning : Theme.success
                        filled: true
                    }

                    Item { Layout.fillWidth: true }

                    RkButton {
                        text: Explore.currentStarred ? "★ Starred" : "☆ Star"
                        variant: Explore.currentStarred ? "secondary" : "ghost"
                        enabled: !Explore.busy
                        onClicked: Explore.toggleStar(root.repo.full_name)
                    }
                    RkButton {
                        visible: !!root.localStatus.exists
                        text: "Terminal"
                        variant: "secondary"
                        onClicked: LocalGit.openTerminal(root.localStatus.path)
                    }
                    RkButton {
                        visible: !!root.localStatus.exists && root.width >= 1080
                        text: "Folder"
                        variant: "ghost"
                        onClicked: LocalGit.openFolder(root.localStatus.path)
                    }
                    RkButton {
                        visible: !root.localStatus.exists
                        text: LocalGit.cloning ? "Cloning…" : "Clone"
                        variant: "secondary"
                        enabled: !LocalGit.cloning
                        onClicked: LocalGit.cloneRepo(root.repo.full_name, Detail.cloneUrl("https"))
                    }
                    RkButton {
                        visible: root.width >= 1020
                        text: "SSH"
                        variant: "ghost"
                        onClicked: root.copy(Detail.cloneUrl("ssh"), "SSH clone URL")
                    }
                    RkButton {
                        text: "GitHub ↗"
                        variant: "ghost"
                        onClicked: Repos.openUrl(Detail.link("repo"))
                    }
                }

                // ------------------------------------------------ tabs
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.spaceXs

                    TabButton {
                        id: tabOverview
                        label: "Overview"
                        active: root.activeTab === "overview"
                        onClicked: root.activeTab = "overview"
                    }
                    TabButton {
                        id: tabCode
                        label: "Code"
                        active: root.activeTab === "code"
                        onClicked: root.activeTab = "code"
                    }
                    TabButton {
                        id: tabIssues
                        label: "Issues"
                        active: root.activeTab === "issues"
                        badge: (root.repo.open_issues || 0) > 0 ? String(root.repo.open_issues) : ""
                        badgeTone: Theme.fgSecondary
                        onClicked: root.activeTab = "issues"
                    }
                    TabButton {
                        id: tabPulls
                        label: "Pull requests"
                        active: root.activeTab === "pulls"
                        badge: (root.repo.open_prs || 0) > 0 ? String(root.repo.open_prs) : ""
                        badgeTone: Theme.fgSecondary
                        onClicked: root.activeTab = "pulls"
                    }
                    TabButton {
                        id: tabActions
                        label: "Actions"
                        active: root.activeTab === "actions"
                        badge: root.ciFailing ? "failing" : ""
                        badgeTone: Theme.danger
                        onClicked: root.activeTab = "actions"
                    }
                    TabButton {
                        id: tabReleases
                        label: "Releases"
                        active: root.activeTab === "releases"
                        onClicked: root.activeTab = "releases"
                    }
                    TabButton {
                        id: tabInsights
                        label: "Insights"
                        active: root.activeTab === "insights"
                        badge: root.issueCount > 0 ? String(root.issueCount) : ""
                        badgeTone: root.health.level === "critical" || root.health.level === "serious" ? Theme.danger : Theme.warning
                        onClicked: root.activeTab = "insights"
                    }
                    TabButton {
                        id: tabSettings
                        label: "Settings"
                        active: root.activeTab === "settings"
                        onClicked: root.activeTab = "settings"
                    }

                    Item { Layout.fillWidth: true }

                    RkText {
                        visible: root.width > 900
                        text: "★ " + Fmt.count(root.repo.stargazers || 0)
                            + "  ·  " + (root.repo.open_prs || 0) + " PRs"
                            + "  ·  " + (root.repo.open_issues || 0) + " issues"
                        role: "caption"
                        muted: true
                    }
                }
            }

            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: Theme.borderWidth
                color: Theme.border
            }
        }

        // ----------------------------------------------------- notices
        RowLayout {
            Layout.fillWidth: true
            Layout.margins: Theme.spaceLg
            visible: Actions.error.length > 0
            spacing: Theme.spaceMd
            RkNotice { Layout.fillWidth: true; kind: "danger"; text: Actions.error }
            RkButton { visible: Actions.errorUrl.length > 0; text: "Fix on GitHub…"; variant: "primary"; onClicked: Repos.openUrl(Actions.errorUrl) }
            RkButton { text: "Dismiss"; variant: "ghost"; onClicked: Actions.clearError() }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.margins: Theme.spaceLg
            visible: LocalGit.error.length > 0
            spacing: Theme.spaceMd
            RkNotice { Layout.fillWidth: true; kind: "danger"; text: LocalGit.error }
            RkButton { text: "Dismiss"; variant: "ghost"; onClicked: LocalGit.clearError() }
        }
        RkBusyBar { Layout.fillWidth: true; running: LocalGit.cloning }

        // ------------------------------------------------ tab body
        Flickable {
            id: flick
            objectName: "workspaceScroll"
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: tabStack.implicitHeight + 2 * Theme.panelPadding
            flickableDirection: Flickable.VerticalFlick
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            T.ScrollBar.vertical: RkScrollBar {}

            onVisibleChanged: if (visible) contentY = 0
            Connections {
                target: root
                function onActiveTabChanged() { flick.contentY = 0 }
            }
            Connections {
                target: Detail
                function onChanged() { flick.contentY = 0 }
            }

            ColumnLayout {
                id: tabStack
                objectName: "workspaceBody"
                x: Theme.panelPadding
                y: Theme.panelPadding
                width: flick.width - 2 * Theme.panelPadding
                spacing: Theme.spaceXxl

                // ============================================ OVERVIEW
                GridLayout {
                    visible: root.activeTab === "overview"
                    Layout.fillWidth: true
                    columns: flick.width >= 940 ? 2 : 1
                    columnSpacing: Theme.spaceXxl
                    rowSpacing: Theme.spaceXxl

                    // Left: Health banner + README
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: flick.width >= 940 ? Math.floor(tabStack.width * 0.67) : tabStack.width
                        Layout.alignment: Qt.AlignTop
                        spacing: Theme.spaceXl

                        // Health callout (only when there are issues)
                        Rectangle {
                            Layout.fillWidth: true
                            visible: root.issueCount > 0
                            implicitHeight: healthCol.implicitHeight + 2 * Theme.spaceLg
                            color: Theme.bgSunken
                            radius: Theme.radius
                            border.width: Theme.borderWidth
                            border.color: root.health.level === "critical" || root.health.level === "serious"
                                ? Theme.tint(Theme.danger, 0.55) : Theme.tint(Theme.warning, 0.55)

                            ColumnLayout {
                                id: healthCol
                                anchors.fill: parent
                                anchors.margins: Theme.spaceLg
                                spacing: Theme.spaceMd

                                RowLayout {
                                    Layout.fillWidth: true
                                    RkText {
                                        text: "NEEDS ATTENTION"
                                        role: "caption"
                                        color: root.health.level === "critical" || root.health.level === "serious" ? Theme.danger : Theme.warning
                                        font.letterSpacing: 1
                                    }
                                    Item { Layout.fillWidth: true }
                                    RkButton {
                                        variant: "ghost"
                                        text: "Full Insights →"
                                        onClicked: root.activeTab = "insights"
                                    }
                                }

                                Repeater {
                                    model: (root.health.flags || []).filter((f) => f.severity !== "info")
                                    RowLayout {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: Theme.spaceMd
                                        RkBadge {
                                            text: modelData.label
                                            tone: modelData.severity === "critical" || modelData.severity === "serious" ? Theme.danger : Theme.warning
                                            filled: modelData.severity === "critical" || modelData.severity === "serious"
                                        }
                                        RkText {
                                            Layout.fillWidth: true
                                            text: modelData.detail
                                            role: "small"
                                            secondary: true
                                            wrapMode: Text.WordWrap
                                            elide: Text.ElideNone
                                        }
                                        RkButton {
                                            visible: modelData.key === "ci"
                                            variant: "secondary"
                                            text: "Open Actions"
                                            onClicked: root.activeTab = "actions"
                                        }
                                        RkButton {
                                            visible: modelData.key !== "ci" && modelData.link.length > 0
                                            variant: "ghost"
                                            text: "View ↗"
                                            onClicked: Repos.openUrl(modelData.link)
                                        }
                                    }
                                }
                            }
                        }

                        // README card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: readmeCol.implicitHeight
                            color: Theme.bgSunken
                            radius: Theme.radius
                            border.width: Theme.borderWidth
                            border.color: Theme.border
                            clip: true

                            ColumnLayout {
                                id: readmeCol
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
                                        RkText {
                                            text: Detail.readmeName || "README.md"
                                            role: "small"
                                            font.weight: Font.DemiBold
                                        }
                                        Item { Layout.fillWidth: true }
                                        RkButton {
                                            visible: Detail.readmeUrl.length > 0
                                            variant: "ghost"
                                            text: "GitHub ↗"
                                            onClicked: Repos.openUrl(Detail.readmeUrl)
                                        }
                                        RkButton {
                                            variant: "ghost"
                                            text: Detail.readmeLoading ? "…" : "Refresh"
                                            enabled: !Detail.readmeLoading
                                            onClicked: Detail.refreshReadme()
                                        }
                                    }
                                    Rectangle {
                                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                        height: Theme.borderWidth
                                        color: Theme.border
                                    }
                                }

                                RkBusyBar { Layout.fillWidth: true; running: Detail.readmeLoading }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.margins: Theme.panelPadding
                                    spacing: Theme.spaceMd

                                    RkNotice {
                                        Layout.fillWidth: true
                                        kind: "danger"
                                        text: Detail.readmeError
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        visible: Detail.readme.length > 0
                                        text: Detail.readme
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

                                    RkText {
                                        Layout.fillWidth: true
                                        visible: !Detail.readmeLoading && Detail.readme.length === 0 && !Detail.readmeError
                                        text: Detail.readmeSynced
                                            ? "No README found at the root of this repository."
                                            : "Loading README…"
                                        muted: true
                                        role: "small"
                                    }
                                }
                            }
                        }
                    }

                    // Right: About, Topics, Categories, Details, GitHub bridges
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: flick.width >= 940 ? Math.floor(tabStack.width * 0.30) : tabStack.width
                        Layout.alignment: Qt.AlignTop
                        spacing: Theme.spaceXl

                        // About card
                        Card {
                            title: "About"
                            actionText: Detail.canAdmin ? "Edit" : ""
                            onActionClicked: root.actions.editDescription(Detail.nodeId)

                            RkText {
                                Layout.fillWidth: true
                                text: root.repo.description || "No description provided."
                                secondary: !!root.repo.description
                                muted: !root.repo.description
                                wrapMode: Text.WordWrap
                                elide: Text.ElideNone
                            }

                            Flow {
                                Layout.fillWidth: true
                                visible: (root.repo.topics || []).length > 0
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

                            Rectangle { Layout.fillWidth: true; height: Theme.borderWidth; color: Theme.border }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                columnSpacing: Theme.spaceLg
                                rowSpacing: Theme.spaceXs
                                component Lbl: RkText { role: "small"; muted: true }
                                component Val: RkText { Layout.fillWidth: true; role: "small"; horizontalAlignment: Text.AlignRight }

                                Lbl { text: "Language" }    Val { text: root.repo.primary_language || "—" }
                                Lbl { text: "License" }     Val { text: root.repo.license_spdx && root.repo.license_spdx !== "NOASSERTION" ? root.repo.license_spdx : (root.repo.license_spdx ? "Other" : "None"); color: root.repo.license_spdx ? Theme.fg : Theme.warning }
                                Lbl { text: "Branch" }      Val { text: root.repo.default_branch || "—" }
                                Lbl { text: "Stars" }       Val { text: Fmt.count(root.repo.stargazers) }
                                Lbl { text: "Forks" }       Val { text: Fmt.count(root.repo.forks) }
                                Lbl { text: "Watchers" }    Val { text: Fmt.count(root.repo.watchers) }
                                Lbl { text: "Size" }        Val { text: root.repo.disk_kb >= 1024 ? (root.repo.disk_kb / 1024).toFixed(1) + " MB" : (root.repo.disk_kb || 0) + " KB" }
                                Lbl { text: "Last push" }   Val { text: Fmt.ago(root.repo.pushed_at, Repos.now) }
                                Lbl { text: "Created" }     Val { text: root.repo.created_at ? root.repo.created_at.substring(0, 10) : "—" }
                                Lbl { text: "Access" }      Val { text: (root.repo.viewer_permission || "—").toLowerCase() }
                            }
                        }

                        // Local Categories
                        Card {
                            title: "Categories"
                            subtitle: "local"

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
                        }

                        // Quick links (all major sections open in-app!)
                        Card {
                            title: "Quick links"
                            Flow {
                                Layout.fillWidth: true
                                spacing: Theme.spaceSm
                                RkButton { text: "Browse code"; variant: "secondary"; onClicked: root.activeTab = "code" }
                                RkButton { text: "Issues (" + (root.repo.open_issues || 0) + ")"; variant: "secondary"; onClicked: root.activeTab = "issues" }
                                RkButton { text: "Pull requests (" + (root.repo.open_prs || 0) + ")"; variant: "secondary"; onClicked: root.activeTab = "pulls" }
                                RkButton { text: "Releases"; variant: "secondary"; onClicked: root.activeTab = "releases" }
                                RkButton { text: "Copy HTTPS"; variant: "ghost"; onClicked: root.copy(Detail.cloneUrl("https"), "HTTPS clone URL") }
                            }
                        }
                    }
                }

                // ============================================ CODE
                CodeTab {
                    visible: root.activeTab === "code"
                    Layout.fillWidth: true
                    onCopied: (what) => root.copied(what)
                }

                // ============================================ ISSUES
                IssuesTab {
                    visible: root.activeTab === "issues"
                    Layout.fillWidth: true
                }

                // ============================================ PULLS
                PullsTab {
                    visible: root.activeTab === "pulls"
                    Layout.fillWidth: true
                }

                // ============================================ ACTIONS
                ColumnLayout {
                    visible: root.activeTab === "actions"
                    Layout.fillWidth: true
                    spacing: Theme.spaceLg

                    ActionsInspector {
                        visible: Workflows.inspecting
                        Layout.fillWidth: true
                        onCopied: (what) => root.copied(what)
                    }

                    ColumnLayout {
                        visible: !Workflows.inspecting
                        Layout.fillWidth: true
                        spacing: Theme.spaceLg

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.spaceMd
                        ColumnLayout {
                            spacing: Theme.spaceXxs
                            RkText { text: "Workflow runs"; role: "title"; font.weight: Font.DemiBold }
                            RkText {
                                text: Detail.runsSynced ? "Synced " + Fmt.ago(Detail.runsSynced, Repos.now) : "Not synced yet"
                                role: "caption"
                                muted: true
                            }
                        }
                        Item { Layout.fillWidth: true }
                        RkButton {
                            visible: Workflows.canRun(Detail.nodeId)
                            text: "Run workflow…"
                            variant: "primary"
                            onClicked: root.openWorkflow()
                        }
                        RkButton {
                            variant: "secondary"
                            text: Detail.runsLoading ? "Refreshing…" : "Refresh"
                            enabled: !Detail.runsLoading
                            onClicked: Detail.refreshRuns()
                        }
                        RkButton {
                            variant: "ghost"
                            text: "Open Actions ↗"
                            onClicked: Repos.openUrl(Detail.link("actions"))
                        }
                    }

                    RkBusyBar { Layout.fillWidth: true; running: Detail.runsLoading }
                    RkNotice { Layout.fillWidth: true; kind: "danger"; text: Detail.runsError }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: Workflows.error.length > 0 && !workflowDialog.visible
                        RkNotice { Layout.fillWidth: true; kind: "danger"; text: Workflows.error }
                        RkButton { visible: Workflows.errorUrl.length > 0; text: "Fix on GitHub…"; onClicked: Repos.openUrl(Workflows.errorUrl) }
                        RkButton { text: "Dismiss"; variant: "ghost"; onClicked: Workflows.clearError() }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        visible: !Detail.runsLoading && Detail.runs.length === 0 && !Detail.runsError
                        implicitHeight: emptyRuns.implicitHeight + 2 * Theme.panelPadding
                        color: Theme.bgSunken
                        radius: Theme.radius
                        border.width: Theme.borderWidth
                        border.color: Theme.border
                        RkText {
                            id: emptyRuns
                            anchors.centerIn: parent
                            text: Detail.runsSynced ? "No workflow runs recorded for this repository." : "Loading workflow runs…"
                            muted: true
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        visible: Detail.runs.length > 0
                        implicitHeight: runsCol.implicitHeight
                        color: Theme.bgSunken
                        radius: Theme.radius
                        border.width: Theme.borderWidth
                        border.color: Theme.border
                        clip: true

                        ColumnLayout {
                            id: runsCol
                            width: parent.width
                            spacing: 0

                            Repeater {
                                model: Detail.runs
                                T.AbstractButton {
                                    id: runRow
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    implicitHeight: runContent.implicitHeight + 2 * Theme.spaceLg
                                    focusPolicy: Qt.StrongFocus
                                    hoverEnabled: true
                                    onClicked: Workflows.inspectRun(Detail.nodeId, modelData)
                                    Keys.onReturnPressed: clicked()

                                    background: Rectangle {
                                        color: runRow.hovered ? Theme.hoverFill : "transparent"
                                        Rectangle {
                                            visible: runRow.index < Detail.runs.length - 1
                                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                            height: Theme.borderWidth
                                            color: Theme.border
                                        }
                                        RkFocusFrame { shown: runRow.activeFocus && runRow.focusReason !== Qt.MouseFocusReason; anchors.margins: 0 }
                                    }

                                    contentItem: RowLayout {
                                        id: runContent
                                        spacing: Theme.spaceXl
                                        RkBadge {
                                            Layout.preferredWidth: 12 * Theme.fontCaption * 0.62 + 2 * Theme.spaceMd
                                            text: root.runLabel(runRow.modelData)
                                            tone: root.runTone(runRow.modelData)
                                            filled: true
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: Theme.spaceXxs
                                            RkText {
                                                Layout.fillWidth: true
                                                text: runRow.modelData.name + (runRow.modelData.run_number ? "  #" + runRow.modelData.run_number : "")
                                                font.weight: Font.DemiBold
                                            }
                                            RkText {
                                                Layout.fillWidth: true
                                                text: [runRow.modelData.head_branch, runRow.modelData.event, Fmt.ago(runRow.modelData.created_at, Repos.now)].filter((x) => !!x).join(" · ")
                                                role: "caption"
                                                muted: true
                                            }
                                        }
                                        RowLayout {
                                            visible: Workflows.canRun(Detail.nodeId)
                                            spacing: Theme.spaceSm
                                            readonly property var r: runRow.modelData
                                            readonly property bool active: !r.conclusion
                                            readonly property bool failed: ["failure", "timed_out", "cancelled", "startup_failure"].indexOf(r.conclusion) >= 0
                                            RkButton {
                                                visible: parent.failed && parent.r.conclusion !== "cancelled"
                                                variant: "secondary"; text: "Re-run failed"
                                                enabled: !Workflows.busy
                                                onClicked: Workflows.runAction(Detail.nodeId, parent.r.id, "rerun-failed")
                                            }
                                            RkButton {
                                                visible: !parent.active
                                                variant: "ghost"; text: "Re-run"
                                                enabled: !Workflows.busy
                                                onClicked: Workflows.runAction(Detail.nodeId, parent.r.id, "rerun")
                                            }
                                            RkButton {
                                                visible: parent.active
                                                variant: "danger"; text: "Cancel"
                                                enabled: !Workflows.busy
                                                onClicked: Workflows.runAction(Detail.nodeId, parent.r.id, "cancel")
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
                }

                // ============================================ RELEASES
                ReleasesTab {
                    visible: root.activeTab === "releases"
                    Layout.fillWidth: true
                }

                // ============================================ INSIGHTS
                ColumnLayout {
                    id: insightsTab
                    visible: root.activeTab === "insights"
                    Layout.fillWidth: true
                    spacing: Theme.spaceXxl

                    // Traffic
                    ColumnLayout {
                        id: trafficBox
                        Layout.fillWidth: true
                        spacing: Theme.spaceLg
                        readonly property bool canPush: ["ADMIN", "MAINTAIN", "WRITE"].indexOf(root.repo.viewer_permission) >= 0
                        readonly property var tdata: Detail.hasRepo && canPush && (Traffic.lastSnapshot !== null) && !Traffic.running
                            ? Traffic.forRepo(root.repo.full_name) : ({ views: [], clones: [], referrers: [], totals: {} })
                        readonly property var totals: tdata.totals || {}
                        property bool showTable: false

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.spaceMd
                            ColumnLayout {
                                spacing: Theme.spaceXxs
                                RkText { text: "Traffic history"; role: "title"; font.weight: Font.DemiBold }
                                RkText {
                                    text: Traffic.lastSnapshot ? "Recorded " + Fmt.ago(Traffic.lastSnapshot, Repos.now) : "Not recorded yet"
                                    role: "caption"
                                    muted: true
                                }
                            }
                            Item { Layout.fillWidth: true }
                            RkChip {
                                visible: trafficBox.canPush
                                text: trafficBox.showTable ? "Hide table" : "Show table"
                                checked: trafficBox.showTable
                                onClicked: trafficBox.showTable = !trafficBox.showTable
                            }
                            RkButton {
                                visible: trafficBox.canPush
                                variant: "secondary"
                                text: Traffic.running ? "Recording…" : "Record now"
                                enabled: !Traffic.running
                                onClicked: Traffic.snapshotNow()
                            }
                        }

                        RkNotice { Layout.fillWidth: true; kind: "danger"; text: Traffic.error }

                        RkText {
                            visible: !trafficBox.canPush
                            text: "GitHub only shares traffic with people who can push to the repository."
                            role: "small"
                            muted: true
                        }

                        // 14-day summary cards
                        GridLayout {
                            visible: trafficBox.canPush
                            Layout.fillWidth: true
                            columns: 3
                            columnSpacing: Theme.spaceLg
                            Repeater {
                                model: [
                                    { label: "Views · 14 days", value: Fmt.count(trafficBox.totals.views14 || 0), sub: (trafficBox.totals.viewUniques14 || 0) + " unique" },
                                    { label: "Clones · 14 days", value: Fmt.count(trafficBox.totals.clones14 || 0), sub: (trafficBox.totals.cloneUniques14 || 0) + " unique" },
                                    { label: "History recorded", value: (trafficBox.totals.days || 0) + " days", sub: trafficBox.totals.since ? "since " + trafficBox.totals.since.substring(5).replace("-", "/") : "not recorded yet" },
                                ]
                                Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 0
                                    implicitHeight: sc.implicitHeight + 2 * Theme.spaceLg
                                    color: Theme.bgSunken
                                    radius: Theme.radius
                                    border.width: Theme.borderWidth
                                    border.color: Theme.border
                                    ColumnLayout {
                                        id: sc
                                        anchors.fill: parent
                                        anchors.margins: Theme.spaceLg
                                        spacing: Theme.spaceXxs
                                        RkText { text: modelData.label; role: "caption"; muted: true }
                                        RkText { text: modelData.value; role: "heading"; font.weight: Font.Bold }
                                        RkText { text: modelData.sub; role: "caption"; secondary: true }
                                    }
                                }
                            }
                        }

                        // Charts side by side when wide
                        GridLayout {
                            visible: trafficBox.canPush
                            Layout.fillWidth: true
                            columns: flick.width >= 980 ? 2 : 1
                            columnSpacing: Theme.spaceXl
                            rowSpacing: Theme.spaceXl

                            Card {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 0
                                RkLineChart {
                                    Layout.fillWidth: true
                                    title: "Views"
                                    unit: "views"
                                    color: Theme.accent
                                    points: trafficBox.tdata.views || []
                                }
                            }
                            Card {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 0
                                RkLineChart {
                                    Layout.fillWidth: true
                                    title: "Clones"
                                    unit: "clones"
                                    color: Theme.info
                                    points: trafficBox.tdata.clones || []
                                }
                            }
                        }

                        // Optional daily table
                        Card {
                            visible: trafficBox.canPush && trafficBox.showTable
                            title: "Daily breakdown (last 30 days)"
                            GridLayout {
                                Layout.fillWidth: true
                                columns: 5
                                columnSpacing: Theme.spaceXl
                                rowSpacing: Theme.spaceXxs
                                Repeater {
                                    model: ["Day", "Views", "Unique", "Clones", "Unique"]
                                    RkText { required property string modelData; text: modelData; role: "caption"; muted: true; Layout.fillWidth: modelData === "Day" }
                                }
                                Repeater {
                                    model: {
                                        const v = trafficBox.tdata.views || [], c = trafficBox.tdata.clones || []
                                        const rows = []
                                        for (let i = v.length - 1; i >= 0 && rows.length < 30; i--)
                                            rows.push([v[i].day, v[i].count, v[i].uniques, c[i] ? c[i].count : 0, c[i] ? c[i].uniques : 0])
                                        return [].concat(...rows)
                                    }
                                    RkText {
                                        required property var modelData
                                        required property int index
                                        text: modelData
                                        role: "small"
                                        color: index % 5 === 0 ? Theme.fgSecondary : (modelData === 0 ? Theme.fgMuted : Theme.fg)
                                        horizontalAlignment: index % 5 === 0 ? Text.AlignLeft : Text.AlignRight
                                        Layout.fillWidth: index % 5 === 0
                                    }
                                }
                            }
                        }

                        // Top referrers
                        Card {
                            visible: trafficBox.canPush && (trafficBox.tdata.referrers || []).length > 0
                            title: "Top referrers · 14 days"
                            Repeater {
                                model: (trafficBox.tdata.referrers || []).slice(0, 8)
                                RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    RkText { Layout.fillWidth: true; text: modelData.referrer; role: "small" }
                                    RkText { text: modelData.count + " views · " + modelData.uniques + " unique"; role: "small"; secondary: true }
                                }
                            }
                        }
                    }

                    // Health audit
                    Card {
                        title: "Health audit"
                        subtitle: "refreshes with repository list"

                        RkText {
                            Layout.fillWidth: true
                            visible: (root.health.flags || []).length === 0
                            text: root.health.archived ? "Archived repositories aren't checked."
                                : root.health.level === "unknown" ? "Not checked yet. Refresh to check."
                                : "✓ All health checks passed."
                            role: "small"
                            color: root.health.level === "ok" && !root.health.archived ? Theme.success : Theme.fgMuted
                        }

                        Repeater {
                            model: root.health.flags || []
                            RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: Theme.spaceLg
                                RkBadge {
                                    text: modelData.label
                                    tone: modelData.severity === "critical" || modelData.severity === "serious" ? Theme.danger
                                        : modelData.severity === "warning" ? Theme.warning : Theme.fgMuted
                                    filled: modelData.severity === "critical" || modelData.severity === "serious"
                                }
                                RkText {
                                    Layout.fillWidth: true
                                    text: modelData.detail
                                    role: "small"
                                    secondary: true
                                    wrapMode: Text.WordWrap
                                    elide: Text.ElideNone
                                }
                                RkButton {
                                    visible: modelData.key === "ci"
                                    variant: "secondary"
                                    text: "Open Actions"
                                    onClicked: root.activeTab = "actions"
                                }
                                RkButton {
                                    visible: modelData.link.length > 0
                                    variant: "ghost"
                                    text: "View ↗"
                                    onClicked: Repos.openUrl(modelData.link)
                                }
                            }
                        }
                    }
                }

                // ============================================ SETTINGS
                ColumnLayout {
                    id: settingsTab
                    visible: root.activeTab === "settings"
                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillWidth: true
                    Layout.maximumWidth: 56 * Theme.fontBody
                    spacing: Theme.spaceXxl

                    readonly property var caps: Detail.hasRepo && root.repo.node_id ? Actions.capabilities(root.repo.node_id) : ({})

                    // General
                    Card {
                        title: "General"

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.spaceLg
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: Theme.spaceXxs
                                RkText { text: "Description"; font.weight: Font.DemiBold }
                                RkText {
                                    Layout.fillWidth: true
                                    text: root.repo.description || "No description"
                                    role: "small"
                                    secondary: !!root.repo.description
                                    muted: !root.repo.description
                                    wrapMode: Text.WordWrap
                                    elide: Text.ElideNone
                                }
                            }
                            RkButton {
                                text: "Edit description"
                                enabled: !!settingsTab.caps.description && !Actions.busy
                                onClicked: root.actions.editDescription(Detail.nodeId)
                            }
                        }

                        Rectangle { Layout.fillWidth: true; height: Theme.borderWidth; color: Theme.border }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.spaceSm
                            RkText { text: "GitHub topics"; font.weight: Font.DemiBold }
                            TopicEditor { Layout.fillWidth: true }
                        }

                        Rectangle { Layout.fillWidth: true; height: Theme.borderWidth; color: Theme.border }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.spaceSm
                            RkText { text: "Local categories"; font.weight: Font.DemiBold }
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
                        }
                    }

                    // Danger Zone
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: dangerCol.implicitHeight + 2 * Theme.panelPadding
                        color: Theme.bgSunken
                        radius: Theme.radius
                        border.width: Theme.borderWidth
                        border.color: Theme.tint(Theme.danger, 0.5)

                        ColumnLayout {
                            id: dangerCol
                            anchors.fill: parent
                            anchors.margins: Theme.panelPadding
                            spacing: Theme.spaceLg

                            RkText {
                                text: "DANGER ZONE"
                                role: "caption"
                                color: Theme.danger
                                font.letterSpacing: 1
                            }

                            DangerRow {
                                title: "Change visibility"
                                detail: "Currently " + (root.repo.visibility || "public").toLowerCase() + ". "
                                    + (settingsTab.caps.visibilityWhy || "Control who can view and clone this repository.")
                                buttonText: root.repo.visibility === "PUBLIC" ? "Make private" : "Make public"
                                buttonEnabled: !!settingsTab.caps.visibility && !Actions.busy
                                onTriggered: root.actions.changeVisibility(Detail.nodeId)
                            }
                            Rectangle { Layout.fillWidth: true; height: Theme.borderWidth; color: Theme.border }

                            DangerRow {
                                title: root.repo.is_archived ? "Unarchive repository" : "Archive repository"
                                detail: settingsTab.caps.archiveWhy || (root.repo.is_archived
                                    ? "Make this repository writable again for everyone with access."
                                    : "Mark as read-only: no pushes, issues, pull requests or comments.")
                                buttonText: root.repo.is_archived ? "Unarchive" : "Archive"
                                buttonEnabled: !!settingsTab.caps.archive && !Actions.busy
                                onTriggered: root.actions.toggleArchive(Detail.nodeId)
                            }
                            Rectangle { Layout.fillWidth: true; height: Theme.borderWidth; color: Theme.border }

                            DangerRow {
                                title: "Transfer ownership"
                                detail: settingsTab.caps.transferWhy || "Transfer this repository to another user or organization."
                                buttonText: "Transfer…"
                                buttonEnabled: !!settingsTab.caps.transfer && !Actions.busy
                                onTriggered: root.actions.transfer(Detail.nodeId)
                            }
                            Rectangle { Layout.fillWidth: true; height: Theme.borderWidth; color: Theme.border }

                            DangerRow {
                                title: "Delete this repository"
                                detail: settingsTab.caps.deleteWhy || "Permanently delete this repository and all of its history, issues and releases."
                                buttonText: "Delete…"
                                buttonVariant: "danger"
                                buttonEnabled: !!settingsTab.caps.delete && !Actions.busy
                                onTriggered: root.actions.remove(Detail.nodeId)
                            }
                        }
                    }
                }
            }
        }
    }

    WorkflowDialog { id: workflowDialog }

    component TabButton: T.AbstractButton {
        id: tb
        property string label: ""
        property bool active: false
        property string badge: ""
        property color badgeTone: Theme.fgMuted
        implicitHeight: Theme.controlHeight
        implicitWidth: tbRow.implicitWidth + 2 * Theme.spaceLg
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Keys.onReturnPressed: clicked()

        contentItem: Row {
            id: tbRow
            anchors.centerIn: parent
            spacing: Theme.spaceSm
            RkText {
                anchors.verticalCenter: parent.verticalCenter
                text: tb.label
                color: tb.active ? Theme.fg : tb.hovered ? Theme.fg : Theme.fgSecondary
                font.weight: tb.active ? Font.DemiBold : Font.Normal
            }
            RkBadge {
                visible: tb.badge.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: tb.badge
                tone: tb.badgeTone
                filled: true
            }
        }
        background: Item {
            Rectangle {
                anchors.fill: parent
                radius: Theme.radius
                color: tb.hovered && !tb.active ? Theme.hoverFill : "transparent"
            }
            Rectangle {
                visible: tb.active
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 2
                color: Theme.accent
            }
            RkFocusFrame { shown: tb.activeFocus && tb.focusReason !== Qt.MouseFocusReason }
        }
    }

    component Card: Rectangle {
        id: cardRoot
        property string title: ""
        property string subtitle: ""
        property string actionText: ""
        signal actionClicked()
        default property alias body: cardCol.data

        Layout.fillWidth: true
        implicitHeight: outerCol.implicitHeight + 2 * Theme.panelPadding
        color: Theme.bgSunken
        radius: Theme.radius
        border.width: Theme.borderWidth
        border.color: Theme.border

        ColumnLayout {
            id: outerCol
            anchors.fill: parent
            anchors.margins: Theme.panelPadding
            spacing: Theme.spaceMd

            RowLayout {
                Layout.fillWidth: true
                visible: cardRoot.title.length > 0
                spacing: Theme.spaceSm
                RkText {
                    text: cardRoot.title.toUpperCase()
                    role: "caption"
                    muted: true
                    font.letterSpacing: 1
                }
                RkText {
                    visible: cardRoot.subtitle.length > 0
                    text: "· " + cardRoot.subtitle
                    role: "caption"
                    muted: true
                }
                Item { Layout.fillWidth: true }
                RkButton {
                    visible: cardRoot.actionText.length > 0
                    variant: "ghost"
                    text: cardRoot.actionText
                    onClicked: cardRoot.actionClicked()
                }
            }

            ColumnLayout {
                id: cardCol
                Layout.fillWidth: true
                spacing: Theme.spaceMd
            }
        }
    }

    component DangerRow: RowLayout {
        id: dr
        property string title: ""
        property string detail: ""
        property string buttonText: ""
        property string buttonVariant: "secondary"
        property bool buttonEnabled: true
        signal triggered()

        Layout.fillWidth: true
        spacing: Theme.spaceXl
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceXxs
            RkText { text: dr.title; font.weight: Font.DemiBold }
            RkText {
                Layout.fillWidth: true
                text: dr.detail
                role: "small"
                secondary: true
                wrapMode: Text.WordWrap
                elide: Text.ElideNone
            }
        }
        RkButton {
            text: dr.buttonText
            variant: dr.buttonVariant
            enabled: dr.buttonEnabled
            onClicked: dr.triggered()
        }
    }
}
