import QtQuick
import QtQuick.Layouts
import Repokase
import "../components"

// Signed-in shell: slim top bar, left navigation rail, and focused main canvas
// switching cleanly between Needs Attention, Repositories (Full or Split), and
// the full-width tabbed Repo Workspace.
FocusScope {
    id: root
    focus: true
    signal aboutRequested()

    property string activeSection: Repos.startupView || "attention" // attention | inbox | repos | pulls | issues
    property bool workspaceOpen: false
    property string workspaceTab: "overview"
    property string workspaceReturnTo: "repos"
    property string flashBanner: ""

    property var sidebarPref: undefined
    readonly property bool autoSidebar: width >= 1060
    onAutoSidebarChanged: sidebarPref = undefined
    readonly property bool showSidebar: sidebarPref === undefined ? autoSidebar : sidebarPref
    readonly property bool showSplitPreview: !workspaceOpen && activeSection === "repos"
        && Repos.repoViewMode === "split" && width >= 940

    function openRepo(nodeId, tab) {
        openRepoItem(nodeId, tab, 0)
    }

    function openRepoItem(nodeId, tab, number) {
        if (!nodeId) return
        workspaceReturnTo = workspaceOpen ? workspaceReturnTo : activeSection
        Detail.select(nodeId)
        listView.selectById(nodeId)
        workspaceTab = tab || "overview"
        workspaceOpen = true
        if (workspaceTab === "issues" && number > 0) Issues.openIssue(nodeId, number)
        else if (workspaceTab === "pulls" && number > 0) Pulls.openPull(nodeId, number)
        workspaceView.focusPrimary()
    }

    function navigateTo(section) {
        workspaceOpen = false
        activeSection = section
        restoreCurrentFocus()
    }

    function closeWorkspace() {
        workspaceOpen = false
        activeSection = workspaceReturnTo || "repos"
        restoreCurrentFocus()
    }

    function setSidebar(shown) {
        sidebarPref = shown === autoSidebar ? undefined : shown
    }

    function showToast(text) {
        flashBanner = text
        toastTimer.restart()
        listView.showFlash(text)
    }

    function restoreCurrentFocus() {
        if (workspaceOpen) workspaceView.focusPrimary()
        else if (activeSection === "attention") attentionView.focusPrimary()
        else if (activeSection === "inbox") inboxView.focusPrimary()
        else if (activeSection === "pulls") globalPullsView.focusPrimary()
        else if (activeSection === "issues") globalIssuesView.focusPrimary()
        else if (activeSection === "explore") exploreView.focusPrimary()
        else listView.focusList()
    }

    function sectionLabel(sec) {
        if (sec === "attention") return "Needs attention"
        if (sec === "inbox") return "Inbox"
        if (sec === "pulls") return "Pull requests"
        if (sec === "issues") return "Issues"
        if (sec === "explore") return "Explore"
        return "Repositories"
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // ------------------------------------------------------ header
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: Theme.controlHeight + 2 * Theme.spaceMd
            color: Theme.bgSunken

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Theme.panelPadding
                anchors.rightMargin: Theme.spaceLg
                spacing: Theme.spaceMd

                RkButton {
                    variant: "ghost"
                    text: "☰"
                    implicitWidth: Theme.controlHeight
                    focusPolicy: Qt.TabFocus
                    onClicked: root.setSidebar(!root.showSidebar)
                    Accessible.name: "Toggle navigation sidebar"
                }

                MouseArea {
                    implicitWidth: brand.implicitWidth
                    implicitHeight: brand.implicitHeight
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.navigateTo(Repos.startupView || "attention")
                    RkText {
                        id: brand
                        text: App.name
                        role: "title"
                        font.weight: Font.Bold
                        color: Theme.accent
                    }
                }

                Item { Layout.fillWidth: true }

                RkButton {
                    text: root.width >= 900 ? "Jump to repo or command…" : "Jump…"
                    hint: "Ctrl+K"
                    variant: "secondary"
                    focusPolicy: Qt.TabFocus
                    onClicked: palette.show(root.restoreCurrentFocus)
                }

                RkButton {
                    text: Repos.refreshing ? "Refreshing…" : "Refresh"
                    hint: root.width >= 1120 ? "Ctrl+R" : ""
                    variant: "ghost"
                    enabled: !Repos.refreshing
                    focusPolicy: Qt.TabFocus
                    onClicked: Repos.refresh()
                }

                RkButton {
                    variant: "ghost"
                    text: "⚙"
                    implicitWidth: Theme.controlHeight
                    focusPolicy: Qt.TabFocus
                    onClicked: prefsDialog.show(root.restoreCurrentFocus)
                    Accessible.name: "Preferences"
                }

                RkButton {
                    variant: "ghost"
                    text: "?"
                    implicitWidth: Theme.controlHeight
                    focusPolicy: Qt.TabFocus
                    onClicked: root.aboutRequested()
                    Accessible.name: "About Repokase and keyboard shortcuts"
                }

                RkAvatar { source: Auth.avatarUrl; name: Auth.login; size: Theme.controlHeight }
                ColumnLayout {
                    visible: root.width >= 1020
                    spacing: 0
                    RkText { text: Auth.displayName.length ? Auth.displayName : Auth.login; role: "small" }
                    RkText { visible: Auth.displayName.length > 0; text: "@" + Auth.login; role: "caption"; muted: true }
                }

                RkButton {
                    variant: "ghost"
                    text: "Sign out"
                    onClicked: Auth.signOut()
                }
            }

            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: Theme.borderWidth
                color: Theme.border
            }
        }

        RkNotice { Layout.fillWidth: true; Layout.margins: Theme.spaceLg; kind: "warning"; text: Auth.notice }
        RkNotice { Layout.fillWidth: true; Layout.margins: Theme.spaceLg; kind: "warning"; text: App.cacheNotice }

        // --------------------------------------------------- main area
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            Sidebar {
                id: sidebar
                Layout.fillHeight: true
                Layout.preferredWidth: implicitWidth
                Layout.minimumWidth: implicitWidth
                visible: root.showSidebar
                activeSection: root.activeSection
                inWorkspace: root.workspaceOpen
                dialogs: dialogs
                onNavigate: (sec) => root.navigateTo(sec)
            }

            AttentionView {
                id: attentionView
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: !root.workspaceOpen && root.activeSection === "attention"
                onOpenRepo: (nodeId, tab) => root.openRepo(nodeId, tab)
                onOpenRepoItem: (nodeId, tab, num) => root.openRepoItem(nodeId, tab, num)
                onOpenInbox: root.navigateTo("inbox")
                onOpenRepositories: (healthFilter) => {
                    Repos.list.health = healthFilter || "any"
                    root.navigateTo("repos")
                }
                onNewRepoRequested: actionDialogs.createRepo()
            }

            InboxView {
                id: inboxView
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: !root.workspaceOpen && root.activeSection === "inbox"
                onOpenRepoItem: (nodeId, tab, num) => root.openRepoItem(nodeId, tab, num)
                onAllowNotificationsRequested: actionDialogs.allowNotifications()
            }

            GlobalWorkView {
                id: globalPullsView
                mode: "pulls"
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: !root.workspaceOpen && root.activeSection === "pulls"
                onOpenRepoItem: (nodeId, tab, num) => root.openRepoItem(nodeId, tab, num)
            }

            GlobalWorkView {
                id: globalIssuesView
                mode: "issues"
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: !root.workspaceOpen && root.activeSection === "issues"
                onOpenRepoItem: (nodeId, tab, num) => root.openRepoItem(nodeId, tab, num)
            }

            ExploreView {
                id: exploreView
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: !root.workspaceOpen && root.activeSection === "explore"
                onOpenRepo: (nodeId, tab) => root.openRepo(nodeId, tab)
                onCopied: (what) => root.showToast("Copied " + what)
            }

            RepoListView {
                id: listView
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: !root.workspaceOpen && root.activeSection === "repos"
                actions: actionDialogs
                onOpenWorkspace: (nodeId, tab) => root.openRepo(nodeId, tab)
                onNewRepoRequested: actionDialogs.createRepo()
            }

            DetailPane {
                id: detailPane
                Layout.fillHeight: true
                Layout.preferredWidth: Math.max(24 * Theme.fontBody, Math.min(34 * Theme.fontBody, root.width * 0.30))
                visible: root.showSplitPreview
                dialogs: dialogs
                actions: actionDialogs
                onCopied: (what) => root.showToast("Copied " + what)
                onOpenWorkspace: (tab) => root.openRepo(Detail.nodeId, tab)
            }

            RepoWorkspaceView {
                id: workspaceView
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.workspaceOpen
                activeTab: root.workspaceTab
                onActiveTabChanged: root.workspaceTab = activeTab
                backLabel: root.sectionLabel(root.workspaceReturnTo)
                dialogs: dialogs
                actions: actionDialogs
                onCopied: (what) => root.showToast("Copied " + what)
                onBack: root.closeWorkspace()
            }
        }
    }

    // Floating toast notification (visible outside RepoListView's status bar)
    Rectangle {
        visible: toastTimer.running && root.flashBanner.length > 0 && (root.workspaceOpen || root.activeSection !== "repos")
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.spaceXl
        implicitWidth: toastLabel.implicitWidth + 2 * Theme.panelPadding
        implicitHeight: toastLabel.implicitHeight + 2 * Theme.spaceMd
        radius: Theme.radius
        color: Theme.bgRaised
        border.width: Theme.borderWidth
        border.color: Theme.accent
        RkText {
            id: toastLabel
            anchors.centerIn: parent
            text: root.flashBanner
            role: "small"
            color: Theme.fg
        }
    }
    Timer { id: toastTimer; interval: 2200 }

    // ------------------------------------------------------- shortcuts
    Shortcut { sequence: "Ctrl+K"; onActivated: palette.show(root.restoreCurrentFocus) }
    Shortcut { sequence: "Ctrl+,"; onActivated: prefsDialog.show(root.restoreCurrentFocus) }
    Shortcut { sequence: "Ctrl+N"; onActivated: actionDialogs.createRepo() }
    Shortcut { sequences: ["Ctrl+R", "F5"]; onActivated: { Repos.refresh(); if (!Auth.needsNotificationsScope) Inbox.refresh() } }
    Shortcut { sequence: "Ctrl+B"; onActivated: root.setSidebar(!root.showSidebar) }
    Shortcut {
        sequence: "Ctrl+I"
        onActivated: {
            Repos.repoViewMode = Repos.repoViewMode === "split" ? "workspace" : "split"
            root.showToast(Repos.repoViewMode === "split" ? "Split preview enabled" : "Full workspace mode enabled")
        }
    }
    Shortcut { sequence: "Ctrl+1"; onActivated: root.navigateTo("attention") }
    Shortcut { sequence: "Ctrl+2"; onActivated: root.navigateTo("inbox") }
    Shortcut { sequence: "Ctrl+3"; onActivated: root.navigateTo("repos") }
    Shortcut { sequence: "Ctrl+4"; onActivated: root.navigateTo("pulls") }
    Shortcut { sequence: "Ctrl+5"; onActivated: root.navigateTo("issues") }
    Shortcut { sequence: "Ctrl+6"; onActivated: root.navigateTo("explore") }

    // --------------------------------------------------------- dialogs
    CategoryDialogs { id: dialogs }
    ActionDialogs {
        id: actionDialogs
        restoreFocus: () => root.restoreCurrentFocus()
        onFlash: (text) => root.showToast(text)
    }
    PreferencesDialog { id: prefsDialog }
    CommandPalette {
        id: palette
        inWorkspace: root.workspaceOpen
        onRepoPicked: (nodeId) => root.openRepo(nodeId, "overview")
        onCommandPicked: (cmd) => {
            if (cmd === "new-repo") actionDialogs.createRepo()
            else if (cmd === "nav:attention") root.navigateTo("attention")
            else if (cmd === "nav:inbox") root.navigateTo("inbox")
            else if (cmd === "nav:repos") root.navigateTo("repos")
            else if (cmd === "nav:pulls") root.navigateTo("pulls")
            else if (cmd === "nav:issues") root.navigateTo("issues")
            else if (cmd === "nav:explore") root.navigateTo("explore")
            else if (cmd === "open-terminal") { if (LocalGit.status && LocalGit.status.path) LocalGit.openTerminal(LocalGit.status.path) }
            else if (cmd === "clone-local") { if (Detail.hasRepo) LocalGit.cloneRepo(Detail.repo.full_name, Detail.cloneUrl("https")) }
            else if (cmd === "toggle-mode") {
                Repos.repoViewMode = Repos.repoViewMode === "split" ? "workspace" : "split"
                root.showToast(Repos.repoViewMode === "split" ? "Split preview enabled" : "Full workspace mode enabled")
            }
            else if (cmd === "refresh") { Repos.refresh(); if (!Auth.needsNotificationsScope) Inbox.refresh() }
            else if (cmd === "preferences") prefsDialog.show(root.restoreCurrentFocus)
            else if (cmd === "about") root.aboutRequested()
            else if (cmd.startsWith("tab:")) root.workspaceTab = cmd.substring(4)
            else if (cmd === "run-workflow") workspaceView.openWorkflow()
            else if (cmd === "copy-https") { Repos.copy(Detail.cloneUrl("https")); root.showToast("Copied HTTPS clone URL") }
            else if (cmd === "copy-ssh") { Repos.copy(Detail.cloneUrl("ssh")); root.showToast("Copied SSH clone URL") }
            else if (cmd === "open-github") Repos.openUrl(Detail.link("repo"))
        }
    }

    Connections {
        target: Actions
        function onDone(message) { root.showToast(message) }
        function onDeleted(nodeId) { if (root.workspaceOpen && Detail.nodeId === nodeId) root.closeWorkspace() }
        function onCreated(nodeId) { root.openRepo(nodeId, "overview") }
    }
    Connections {
        target: Workflows
        function onDone(message) { root.showToast(message) }
    }
    Connections {
        target: Issues
        function onDone(message) { root.showToast(message) }
    }
    Connections {
        target: Pulls
        function onDone(message) { root.showToast(message) }
    }
    Connections {
        target: Inbox
        function onDone(message) { root.showToast(message) }
    }
    Connections {
        target: Releases
        function onDone(message) { root.showToast(message) }
    }
    Connections {
        target: Explore
        function onDone(message) { root.showToast(message) }
        function onForked(nodeId) { root.openRepo(nodeId, "overview") }
    }
    Connections {
        target: LocalGit
        function onDone(message) { root.showToast(message) }
    }

    Component.onCompleted: {
        activeSection = Repos.startupView || "attention"
        restoreCurrentFocus()
    }
}
