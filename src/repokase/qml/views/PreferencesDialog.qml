import QtQuick
import QtQuick.Layouts
import Repokase
import "../components"

// User preferences: startup view and repository layout mode.
// Changes save immediately to the local cache.
RkDialog {
    id: dialog
    title: "Preferences"
    message: "Choose how Repokase opens and how repositories are displayed."
    width: Math.min(parent ? parent.width - 2 * Theme.spaceHuge : 520, 38 * Theme.fontBody)
    onOpened: doneBtn.forceActiveFocus(Qt.TabFocusReason)

    ColumnLayout {
        Layout.fillWidth: true
        spacing: Theme.spaceSm

        RkText { text: "START ON"; role: "caption"; muted: true; font.letterSpacing: 1 }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceMd
            RkChip {
                text: "Needs attention"
                checked: Repos.startupView === "attention"
                tone: Theme.accent
                onClicked: Repos.startupView = "attention"
            }
            RkChip {
                text: "Repositories"
                checked: Repos.startupView === "repos"
                tone: Theme.accent
                onClicked: Repos.startupView = "repos"
            }
        }
        RkText {
            Layout.fillWidth: true
            role: "caption"
            muted: true
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
            text: Repos.startupView === "attention"
                ? "Opens to a prioritized overview of security alerts, failing CI, stale PRs and recent repos."
                : "Opens directly to your searchable repository list."
        }
    }

    Rectangle { Layout.fillWidth: true; height: Theme.borderWidth; color: Theme.border }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: Theme.spaceSm

        RkText { text: "REPOSITORY VIEW"; role: "caption"; muted: true; font.letterSpacing: 1 }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceMd
            RkChip {
                text: "Full workspace"
                checked: Repos.repoViewMode === "workspace"
                tone: Theme.accent
                onClicked: Repos.repoViewMode = "workspace"
            }
            RkChip {
                text: "Split preview beside list"
                checked: Repos.repoViewMode === "split"
                tone: Theme.accent
                onClicked: Repos.repoViewMode = "split"
            }
        }
        RkText {
            Layout.fillWidth: true
            role: "caption"
            muted: true
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
            text: Repos.repoViewMode === "workspace"
                ? "Selecting a repository opens its full tabbed workspace (Overview, Code, Issues, Pull requests, Actions, Releases, Insights, Settings)."
                : "Clicking a repository shows a summary preview beside the list; press Enter or click Open workspace for the full view."
        }
    }

    Rectangle { Layout.fillWidth: true; height: Theme.borderWidth; color: Theme.border }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: Theme.spaceSm

        RkText { text: "LOCAL PROJECTS FOLDER"; role: "caption"; muted: true; font.letterSpacing: 1 }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.spaceMd
            RkTextField {
                id: projectsField
                Layout.fillWidth: true
                text: LocalGit.projectsDir
                placeholderText: "~/Projects"
                onEditingFinished: LocalGit.projectsDir = text
                onAccepted: LocalGit.projectsDir = text
            }
            RkButton {
                text: "Rescan"
                variant: "secondary"
                onClicked: { LocalGit.projectsDir = projectsField.text; LocalGit.rescan() }
            }
        }
        RkText {
            Layout.fillWidth: true
            role: "caption"
            muted: true
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
            text: "Repokase scans this folder for git clones to show local branch/dirty status, open terminals, and clone new repositories here."
        }
    }

    buttons: [
        RkButton { id: doneBtn; text: "Done"; variant: "primary"; hint: "Esc"; onClicked: { LocalGit.projectsDir = projectsField.text; dialog.close() } }
    ]
}
