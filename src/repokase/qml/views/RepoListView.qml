import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Repokase
import "../components"
import "fmt.js" as Fmt

// Clean 1-row toolbar (search, Filters popover, Sort, layout toggle, + New)
// + removable active filter chips + sortable repository table.
FocusScope {
    id: root

    readonly property var list: Repos.list
    property string selectedId: ""
    property int anchorRow: 0
    property string flash: ""
    property var actions
    // Request opening the full tabbed workspace for the selected repo.
    signal openWorkspace(string nodeId, string tab)
    signal newRepoRequested()
    onSelectedIdChanged: Detail.select(selectedId)

    function showFlash(text) { flash = text; copiedTimer.restart() }
    function focusList() { listView.forceActiveFocus(Qt.TabFocusReason) }
    function focusSearch() { search.forceActiveFocus(Qt.ShortcutFocusReason); search.selectAll() }
    function currentRepo() { return listView.currentIndex >= 0 ? list.get(listView.currentIndex) : null }
    function select(i) {
        if (listView.count === 0) return
        listView.currentIndex = Math.max(0, Math.min(listView.count - 1, i))
        const r = currentRepo()
        root.selectedId = r ? r.node_id : ""
    }
    function selectById(nodeId) {
        const i = nodeId ? list.rowOf(nodeId) : -1
        if (i >= 0) select(i)
        else root.selectedId = nodeId
    }
    function reselect() {
        const i = root.selectedId ? list.rowOf(root.selectedId) : -1
        listView.currentIndex = i >= 0 ? i : (listView.count > 0 ? 0 : -1)
        const r = currentRepo()
        root.selectedId = r ? r.node_id : ""
    }

    readonly property int activeFilterCount:
        (Repos.list.visibility !== "all" ? 1 : 0)
        + (Repos.list.archived !== "hide" ? 1 : 0)
        + (Repos.list.forks !== "include" ? 1 : 0)
        + (Repos.list.health !== "any" ? 1 : 0)
        + (Repos.list.language.length > 0 ? 1 : 0)

    readonly property bool hasChips: activeFilterCount > 0 || Repos.list.owner.length > 0 || Repos.list.category !== -1

    function categoryName(cid) {
        if (cid === 0) return "Uncategorized"
        const found = Repos.categories.find((c) => c.id === cid)
        return found ? found.name : "Category"
    }

    Connections {
        target: Repos.list
        function onChanged() { Qt.callLater(root.reselect) }
    }

    Shortcut { sequences: ["Ctrl+F", "/"]; enabled: root.visible && !search.activeFocus; onActivated: root.focusSearch() }

    QtObject {
        id: geom
        readonly property real cell: Theme.fontSmall * 0.62
        readonly property int padX: Theme.rowPaddingX
        readonly property int gap: Theme.spaceXxl
        readonly property int rowHeight: Theme.fontBody + Theme.fontSmall + Theme.spaceXxs + 2 * Theme.spaceLg + 2
        readonly property int numWidth: Math.ceil(cell * 8)
        readonly property int dateWidth: Math.ceil(cell * 10)
        readonly property int langWidth: Math.ceil(cell * 14)
        readonly property bool showLang: root.width > 760
        readonly property int scrollInset: vbar.visible ? vbar.width : 0
        readonly property bool marking: Repos.markedCount > 0
        readonly property var numeric: [
            { key: "stars", role: "stars", title: "Stars", visible: true },
            { key: "forks", role: "forks", title: "Forks", visible: root.width > 980 },
            { key: "watchers", role: "watchers", title: "Watch", visible: root.width > 1120 },
            { key: "issues", role: "issues", title: "Issues", visible: root.width > 680 },
            { key: "prs", role: "prs", title: "PRs", visible: root.width > 680 },
        ]
        function showOwner(owner) { return owner !== Auth.login }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // -------------------------------------------- single-row toolbar
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: toolbarRow.implicitHeight + 2 * Theme.spaceLg
            color: Theme.bg

            RowLayout {
                id: toolbarRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: geom.padX
                anchors.rightMargin: geom.padX
                spacing: Theme.spaceMd

                RkTextField {
                    id: search
                    Layout.fillWidth: true
                    Layout.maximumWidth: 32 * Theme.fontBody
                    Layout.minimumWidth: 12 * Theme.fontBody
                    placeholderText: "Search repos, topics, languages"
                    hint: "/"
                    text: Repos.list.search
                    onTextEdited: Repos.list.search = text
                    onTextChanged: if (text === "") Repos.list.search = ""
                    Keys.onEscapePressed: {
                        if (text.length) { clear(); Repos.list.search = "" } else root.focusList()
                    }
                    Keys.onDownPressed: root.focusList()
                    Keys.onReturnPressed: root.focusList()
                    KeyNavigation.tab: filtersBtn
                }

                RkButton {
                    id: filtersBtn
                    text: root.activeFilterCount > 0 ? "Filters (" + root.activeFilterCount + ")" : "Filters ▾"
                    variant: root.activeFilterCount > 0 ? "primary" : "secondary"
                    onClicked: filtersPopup.visible ? filtersPopup.close() : filtersPopup.open()
                }

                RkComboBox {
                    label: "Sort"
                    model: [
                        { text: "Last push", value: "pushed" },
                        { text: "Health", value: "health" },
                        { text: "Name", value: "name" },
                        { text: "Stars", value: "stars" },
                        { text: "Forks", value: "forks" },
                        { text: "Open issues", value: "issues" },
                        { text: "Open PRs", value: "prs" },
                        { text: "Language", value: "language" },
                        { text: "Updated", value: "updated" },
                        { text: "Created", value: "created" },
                    ]
                    current: Repos.list.sortKey
                    accentNonDefault: false
                    onPicked: (v) => Repos.list.sortKey = v
                }

                RkButton {
                    text: Repos.list.descending ? "↓" : "↑"
                    implicitWidth: Theme.controlHeight
                    onClicked: Repos.list.descending = !Repos.list.descending
                    Accessible.name: Repos.list.descending ? "Sort descending" : "Sort ascending"
                }

                Item { Layout.fillWidth: true }

                RkButton {
                    visible: root.width >= 760
                    variant: "ghost"
                    text: Repos.repoViewMode === "split" ? "Split view" : "Full view"
                    onClicked: Repos.repoViewMode = Repos.repoViewMode === "split" ? "workspace" : "split"
                    Accessible.name: "Switch between full workspace and split preview"
                }

                RkButton {
                    text: "+ New"
                    variant: "primary"
                    onClicked: root.newRepoRequested()
                }
            }
        }

        // ---------------------------------------- active filter chips
        Rectangle {
            Layout.fillWidth: true
            visible: root.hasChips
            implicitHeight: chipFlow.implicitHeight + Theme.spaceMd
            color: Theme.bg

            Flow {
                id: chipFlow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: geom.padX
                anchors.rightMargin: geom.padX
                spacing: Theme.spaceSm

                RkChip {
                    visible: Repos.list.category !== -1
                    text: "category: " + root.categoryName(Repos.list.category)
                    tone: Theme.accent
                    checked: true
                    removable: true
                    onRemoved: Repos.list.category = -1
                    onClicked: Repos.list.category = -1
                }
                RkChip {
                    visible: Repos.list.owner.length > 0
                    text: "owner: " + Repos.list.owner
                    tone: Theme.accent
                    checked: true
                    removable: true
                    onRemoved: Repos.list.owner = ""
                    onClicked: Repos.list.owner = ""
                }
                RkChip {
                    visible: Repos.list.visibility !== "all"
                    text: "visibility: " + Repos.list.visibility
                    tone: Theme.info
                    checked: true
                    removable: true
                    onRemoved: Repos.list.visibility = "all"
                    onClicked: Repos.list.visibility = "all"
                }
                RkChip {
                    visible: Repos.list.archived !== "hide"
                    text: "archived: " + Repos.list.archived
                    tone: Theme.info
                    checked: true
                    removable: true
                    onRemoved: Repos.list.archived = "hide"
                    onClicked: Repos.list.archived = "hide"
                }
                RkChip {
                    visible: Repos.list.forks !== "include"
                    text: "forks: " + Repos.list.forks
                    tone: Theme.info
                    checked: true
                    removable: true
                    onRemoved: Repos.list.forks = "include"
                    onClicked: Repos.list.forks = "include"
                }
                RkChip {
                    visible: Repos.list.health !== "any"
                    text: "health: " + (Repos.list.health === "attention" ? "needs attention" : Repos.list.health)
                    tone: Repos.list.health === "attention" ? Theme.warning : Theme.success
                    checked: true
                    removable: true
                    onRemoved: Repos.list.health = "any"
                    onClicked: Repos.list.health = "any"
                }
                RkChip {
                    visible: Repos.list.language.length > 0
                    text: "lang: " + Repos.list.language
                    tone: Theme.info
                    checked: true
                    removable: true
                    onRemoved: Repos.list.language = ""
                    onClicked: Repos.list.language = ""
                }
                RkButton {
                    variant: "ghost"
                    text: "Clear all"
                    onClicked: { Repos.list.resetFilters(); search.clear() }
                }
            }
        }

        RkBusyBar { Layout.fillWidth: true; running: Repos.refreshing }

        // ------------------------------------------------------ bulk bar
        Rectangle {
            Layout.fillWidth: true
            visible: Repos.markedCount > 0
            implicitHeight: bulkRow.implicitHeight + 2 * Theme.spaceMd
            color: Theme.tint(Theme.accent, 0.10)
            Rectangle { anchors { left: parent.left; top: parent.top; bottom: parent.bottom } width: 3; color: Theme.accent }

            Flow {
                id: bulkRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: geom.padX
                anchors.rightMargin: geom.padX
                spacing: Theme.spaceMd

                RkText {
                    height: Theme.controlHeight
                    verticalAlignment: Text.AlignVCenter
                    text: Repos.markedCount + " marked" + (Repos.hiddenMarked > 0 ? " (" + Repos.hiddenMarked + " hidden)" : "")
                    font.weight: Font.DemiBold
                }
                RkButton { text: "Archive"; enabled: !Actions.busy; onClicked: root.actions.bulkArchive(true) }
                RkButton { text: "Unarchive"; enabled: !Actions.busy; onClicked: root.actions.bulkArchive(false) }
                RkComboBox {
                    visible: Repos.categories.length > 0
                    accentNonDefault: false
                    model: [{ text: "Category…", value: "" }]
                        .concat(Repos.categories.map((c) => ({ text: "Add to " + c.name, value: "add:" + c.id })))
                        .concat(Repos.categories.map((c) => ({ text: "Remove from " + c.name, value: "rm:" + c.id })))
                    current: ""
                    onPicked: (v) => {
                        if (!v) return
                        const [op, id] = v.split(":")
                        Repos.setCategoryForMarked(parseInt(id), op === "add")
                        root.showFlash((op === "add" ? "Added " : "Removed ") + Repos.markedCount + " repos")
                        currentIndex = 0
                    }
                }
                RkButton { text: "Mark all"; variant: "ghost"; hint: "Ctrl+A"; onClicked: Repos.markAllVisible() }
                RkButton { text: "Clear"; variant: "ghost"; hint: "Esc"; onClicked: Repos.clearMarks() }
            }
        }
        Rectangle { Layout.fillWidth: true; height: Theme.borderWidth; color: Theme.border; visible: !Repos.refreshing }

        RkNotice {
            Layout.fillWidth: true
            Layout.margins: Theme.spaceLg
            kind: "danger"
            text: Repos.error
        }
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
            property bool dismissed: false
            Layout.fillWidth: true
            Layout.leftMargin: Theme.spaceLg
            Layout.rightMargin: Theme.spaceLg
            Layout.topMargin: Theme.spaceSm
            visible: Auth.needsOrgScope && !dismissed
            spacing: Theme.spaceMd
            RkNotice {
                Layout.fillWidth: true
                kind: "warning"
                text: "Repositories you reach through organizations are missing: this sign-in can't see your organization memberships."
            }
            RkButton { text: "Allow…"; variant: "primary"; onClicked: root.actions.allowOrganizations() }
            RkButton { text: "Not now"; variant: "ghost"; onClicked: parent.dismissed = true }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.spaceLg
            Layout.rightMargin: Theme.spaceLg
            Layout.topMargin: Theme.spaceSm
            visible: Repos.restrictedOrgs.length > 0
            spacing: Theme.spaceMd
            RkNotice {
                Layout.fillWidth: true
                kind: "warning"
                text: Repos.restrictedOrgs.join(", ")
                    + (Repos.restrictedOrgs.length === 1 ? " restricts" : " restrict")
                    + " third-party apps, so their repositories are hidden. Grant Repokase access on GitHub, then refresh."
            }
            RkButton { text: "Grant access…"; variant: "primary"; onClicked: Repos.openUrl(Auth.appAccessUrl) }
        }
        Repeater {
            model: Repos.warnings
            RkNotice {
                required property string modelData
                Layout.fillWidth: true
                Layout.leftMargin: Theme.spaceLg
                Layout.rightMargin: Theme.spaceLg
                Layout.topMargin: Theme.spaceSm
                kind: "warning"
                text: modelData
            }
        }

        // ------------------------------------------------------- header
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: Theme.controlHeight
            color: Theme.bgSunken

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: geom.padX
                anchors.rightMargin: geom.padX + geom.scrollInset
                spacing: geom.gap

                RkHeaderCell {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 0
                    text: "Repository"
                    key: "name"; align: Text.AlignLeft
                    activeKey: Repos.list.sortKey; descending: Repos.list.descending
                    onClicked: Repos.list.sortBy(key)
                }
                RkHeaderCell {
                    Layout.preferredWidth: geom.langWidth
                    Layout.minimumWidth: geom.langWidth
                    visible: geom.showLang
                    text: "Language"
                    key: "language"; align: Text.AlignLeft
                    activeKey: Repos.list.sortKey; descending: Repos.list.descending
                    onClicked: Repos.list.sortBy(key)
                }
                Repeater {
                    model: geom.numeric
                    RkHeaderCell {
                        required property var modelData
                        Layout.preferredWidth: geom.numWidth
                        Layout.minimumWidth: geom.numWidth
                        visible: modelData.visible
                        text: modelData.title
                        key: modelData.key
                        activeKey: Repos.list.sortKey; descending: Repos.list.descending
                        onClicked: Repos.list.sortBy(key)
                    }
                }
                RkHeaderCell {
                    Layout.preferredWidth: geom.dateWidth
                    Layout.minimumWidth: geom.dateWidth
                    text: "Pushed"
                    key: "pushed"
                    activeKey: Repos.list.sortKey; descending: Repos.list.descending
                    onClicked: Repos.list.sortBy(key)
                }
            }
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: Theme.borderWidth
                color: Theme.border
            }
        }

        // --------------------------------------------------------- list
        ListView {
            id: listView
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            focus: true
            activeFocusOnTab: true
            model: Repos.list
            currentIndex: -1
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationEnabled: true
            highlightMoveDuration: 0
            reuseItems: true
            T.ScrollBar.vertical: RkScrollBar { id: vbar }

            readonly property int pageRows: Math.max(1, Math.floor(height / geom.rowHeight) - 1)

            delegate: RepoRow {
                cols: geom
                selected: ListView.isCurrentItem
                keyboardFocus: listView.activeFocus
                onPicked: (mods) => {
                    if (mods & Qt.ShiftModifier) {
                        Repos.markRange(root.anchorRow, index)
                        root.select(index)
                        listView.forceActiveFocus(Qt.MouseFocusReason)
                    } else if (mods & Qt.ControlModifier) {
                        Repos.toggleMark(nodeId)
                        root.anchorRow = index
                        root.select(index)
                        listView.forceActiveFocus(Qt.MouseFocusReason)
                    } else {
                        root.anchorRow = index
                        root.select(index)
                        if (Repos.repoViewMode === "workspace" && Repos.markedCount === 0) {
                            root.openWorkspace(nodeId, "overview")
                        } else {
                            listView.forceActiveFocus(Qt.MouseFocusReason)
                        }
                    }
                }
                onActivated: {
                    root.select(index)
                    root.openWorkspace(nodeId, "overview")
                }
            }

            onCurrentIndexChanged: {
                const r = root.currentRepo()
                if (r) root.selectedId = r.node_id
            }

            Keys.onPressed: (event) => {
                const r = root.currentRepo()
                if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_A) {
                    Repos.markAllVisible(); event.accepted = true; return
                }
                if ((event.modifiers & Qt.ShiftModifier) && [Qt.Key_Down, Qt.Key_Up, Qt.Key_J, Qt.Key_K].indexOf(event.key) >= 0) {
                    if (r) Repos.setMarked(r.node_id, true)
                    root.select(currentIndex + ((event.key === Qt.Key_Down || event.key === Qt.Key_J) ? 1 : -1))
                    const n = root.currentRepo()
                    if (n) Repos.setMarked(n.node_id, true)
                    event.accepted = true; return
                }
                if (event.key === Qt.Key_Escape && Repos.markedCount > 0) {
                    Repos.clearMarks(); event.accepted = true; return
                }
                if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return
                switch (event.key) {
                case Qt.Key_X:
                case Qt.Key_Space:
                    if (r) { Repos.toggleMark(r.node_id); root.anchorRow = currentIndex } break
                case Qt.Key_J: root.select(currentIndex + 1); break
                case Qt.Key_K: root.select(currentIndex - 1); break
                case Qt.Key_G:
                    root.select(event.modifiers & Qt.ShiftModifier ? count - 1 : 0); break
                case Qt.Key_Home: root.select(0); break
                case Qt.Key_End: root.select(count - 1); break
                case Qt.Key_PageDown: root.select(currentIndex + pageRows); break
                case Qt.Key_PageUp: root.select(currentIndex - pageRows); break
                case Qt.Key_Return:
                case Qt.Key_Enter:
                case Qt.Key_L:
                case Qt.Key_Right:
                    if (r) root.openWorkspace(r.node_id, "overview"); break
                case Qt.Key_O:
                    if (r) Repos.openUrl(r.url); break
                case Qt.Key_E:
                    if (r) root.actions.editDescription(r.node_id); break
                case Qt.Key_A:
                    if (!(event.modifiers & Qt.ShiftModifier)) return
                    if (r) root.actions.toggleArchive(r.node_id); break
                case Qt.Key_V:
                    if (!(event.modifiers & Qt.ShiftModifier)) return
                    if (r) root.actions.changeVisibility(r.node_id); break
                case Qt.Key_T:
                    if (!(event.modifiers & Qt.ShiftModifier)) return
                    if (r) root.actions.transfer(r.node_id); break
                case Qt.Key_Delete:
                    if (r) root.actions.remove(r.node_id); break
                case Qt.Key_C:
                    if (r) { Repos.copy(r.url); root.showFlash("Copied URL") } break
                case Qt.Key_1: case Qt.Key_2: case Qt.Key_3:
                case Qt.Key_4: case Qt.Key_5: case Qt.Key_6:
                case Qt.Key_7: case Qt.Key_8: case Qt.Key_9: {
                    const cid = Repos.categoryIdAt(event.key - Qt.Key_0)
                    if (r && cid >= 0) {
                        const had = (r.category_ids || []).indexOf(cid) >= 0
                        Repos.toggleCategory(r.node_id, cid)
                        const cat = Repos.categories.find((c) => c.id === cid)
                        root.showFlash((had ? "Removed from " : "Added to ") + (cat ? cat.name : "category"))
                    }
                    break
                }
                case Qt.Key_Escape:
                    if (Repos.list.search.length) { search.clear(); Repos.list.search = "" } break
                default: return
                }
                event.accepted = true
            }

            ColumnLayout {
                anchors.centerIn: parent
                visible: listView.count === 0
                spacing: Theme.spaceLg
                RkText {
                    Layout.alignment: Qt.AlignHCenter
                    role: "title"
                    text: Repos.total === 0
                        ? (Repos.refreshing ? "Fetching your repositories…" : "No repositories yet")
                        : "No repositories match"
                }
                RkText {
                    Layout.alignment: Qt.AlignHCenter
                    muted: true
                    visible: Repos.total > 0
                    text: Repos.total + " hidden by the current search and filters"
                }
                RkButton {
                    Layout.alignment: Qt.AlignHCenter
                    visible: Repos.total > 0
                    text: "Clear filters"
                    onClicked: { Repos.list.resetFilters(); search.clear() }
                }
            }
        }

        // --------------------------------------------------- status bar
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: status.implicitHeight + 2 * Theme.spaceSm
            color: Theme.bgSunken
            Rectangle {
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: Theme.borderWidth
                color: Theme.border
            }

            RowLayout {
                id: status
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: geom.padX
                anchors.rightMargin: geom.padX
                spacing: Theme.spaceXl

                RkText {
                    role: "caption"
                    text: Actions.busy ? Actions.busyLabel
                        : Workflows.busy ? Workflows.busyLabel
                        : Traffic.running ? Traffic.progress
                        : copiedTimer.running ? root.flash
                        : Repos.list.count === Repos.total ? Repos.total + " repos"
                        : Repos.list.count + " of " + Repos.total + " repos"
                    color: Actions.busy || Workflows.busy || Traffic.running ? Theme.warning : copiedTimer.running ? Theme.success : Theme.fgSecondary
                }
                RkText {
                    role: "caption"
                    muted: true
                    text: Repos.refreshing ? Repos.progress
                        : "Synced " + Fmt.agoMs(Repos.lastSynced, Repos.now)
                }
                Item { Layout.fillWidth: true }
                RkText {
                    role: "caption"
                    visible: Auth.rateRemaining >= 0
                    color: Auth.rateRemaining < Auth.rateLimit * 0.1 ? Theme.warning : Theme.fgMuted
                    text: "API " + Auth.rateRemaining + "/" + Auth.rateLimit
                }
            }
        }
    }

    // ------------------------------------------------- Filters popover
    T.Popup {
        id: filtersPopup
        parent: filtersBtn
        y: filtersBtn.height + Theme.spaceXs
        width: 24 * Theme.fontBody
        padding: Theme.panelPadding
        focus: true
        closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutsideParent

        background: Rectangle {
            color: Theme.bgRaised
            radius: Theme.radius
            border.width: Theme.borderWidth
            border.color: Theme.focusRing
        }

        contentItem: ColumnLayout {
            spacing: Theme.spaceMd

            RowLayout {
                Layout.fillWidth: true
                RkText { text: "FILTERS"; role: "caption"; muted: true; font.letterSpacing: 1 }
                Item { Layout.fillWidth: true }
                RkButton {
                    visible: Repos.list.filtered
                    variant: "ghost"
                    text: "Reset"
                    onClicked: { Repos.list.resetFilters(); search.clear() }
                }
            }

            RkComboBox {
                Layout.fillWidth: true
                label: "Visibility"
                model: [
                    { text: "All", value: "all" },
                    { text: "Public", value: "public" },
                    { text: "Private", value: "private" },
                    { text: "Internal", value: "internal" },
                ]
                current: Repos.list.visibility
                onPicked: (v) => Repos.list.visibility = v
            }
            RkComboBox {
                Layout.fillWidth: true
                label: "Archived"
                model: [
                    { text: "Hide", value: "hide" },
                    { text: "Include", value: "include" },
                    { text: "Only", value: "only" },
                ]
                current: Repos.list.archived
                onPicked: (v) => Repos.list.archived = v
            }
            RkComboBox {
                Layout.fillWidth: true
                label: "Forks"
                model: [
                    { text: "Include", value: "include" },
                    { text: "Hide", value: "hide" },
                    { text: "Only", value: "only" },
                ]
                current: Repos.list.forks
                onPicked: (v) => Repos.list.forks = v
            }
            RkComboBox {
                Layout.fillWidth: true
                label: "Health"
                model: [
                    { text: "Any", value: "any" },
                    { text: "Needs attention", value: "attention" },
                    { text: "Healthy", value: "healthy" },
                ]
                current: Repos.list.health
                onPicked: (v) => Repos.list.health = v
            }
            RkComboBox {
                Layout.fillWidth: true
                visible: Repos.languages.length > 1
                label: "Language"
                model: [{ text: "Any", value: "" }].concat(
                    Repos.languages.map((l) => ({ text: l, value: l })))
                current: Repos.list.language
                onPicked: (v) => Repos.list.language = v
            }
            RkComboBox {
                Layout.fillWidth: true
                visible: Repos.owners.length > 1
                label: "Owner"
                model: [{ text: "Any", value: "" }].concat(
                    Repos.owners.map((o) => ({ text: o, value: o })))
                current: Repos.list.owner
                onPicked: (v) => Repos.list.owner = v
            }
        }
    }

    Timer { id: copiedTimer; interval: 1800 }

    Component.onCompleted: { root.reselect() }
}
