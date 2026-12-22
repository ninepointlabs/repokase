"""Local Git awareness, cloning, and terminal/folder launch (`LocalGit` singleton)."""

from __future__ import annotations

import asyncio
import logging
from pathlib import Path

from PySide6.QtCore import Property, QObject, QUrl, Signal, Slot
from PySide6.QtGui import QDesktopServices

from .. import local_git
from ..cache import store
from .detail_controller import DetailController
from .repo_controller import RepoController

log = logging.getLogger(__name__)

LOCAL_GIT_KEY = "ui.localGit"


class LocalGitController(QObject):
    changed = Signal()
    statusChanged = Signal()
    done = Signal(str)

    def __init__(self, repos: RepoController, detail: DetailController, parent=None):
        super().__init__(parent)
        self._repos = repos
        self._detail = detail
        raw = store.get_setting(repos.conn, LOCAL_GIT_KEY, {}) or {}
        self._projects_dir = (
            raw.get("projectsDir")
            if isinstance(raw, dict) and isinstance(raw.get("projectsDir"), str) and raw.get("projectsDir").strip()
            else local_git.default_projects_dir()
        )
        self._index: dict[str, str] = {}
        self._current_full_name = ""
        self._status: dict = {"exists": False, "path": "", "branch": "", "dirty": False, "ahead": 0, "behind": 0}
        self._cloning = False
        self._clone_label = ""
        self._error = ""
        self._status_task: asyncio.Task | None = None
        self._clone_task: asyncio.Task | None = None

        self.rescan()
        detail.changed.connect(self._on_detail_changed)

    def _set_projects_dir(self, value: str) -> None:
        cleaned = (value or "").strip()
        if not cleaned or cleaned == self._projects_dir:
            return
        self._projects_dir = cleaned
        store.set_setting(self._repos.conn, LOCAL_GIT_KEY, {"projectsDir": self._projects_dir})
        self.rescan()
        self.changed.emit()

    @Slot()
    def rescan(self) -> None:
        self._index = local_git.scan_local_repos(self._projects_dir)
        self.changed.emit()
        if self._current_full_name:
            self.refreshStatus()

    def _on_detail_changed(self) -> None:
        full = (self._detail.property("repo") or {}).get("full_name") or ""
        self._current_full_name = full
        self._error = ""
        self.refreshStatus()

    @Slot(str, result=str)
    def localPathFor(self, full_name: str) -> str:
        return local_git.lookup_local_path(self._index, full_name)

    @Slot()
    def refreshStatus(self) -> None:
        if self._status_task and not self._status_task.done():
            self._status_task.cancel()
        path = self.localPathFor(self._current_full_name)
        if not path:
            self._status = {"exists": False, "path": "", "branch": "", "dirty": False, "ahead": 0, "behind": 0}
            self.statusChanged.emit()
            return
        self._status = {"exists": True, "path": path, "branch": "", "dirty": False, "ahead": 0, "behind": 0}
        self.statusChanged.emit()
        self._status_task = asyncio.ensure_future(self._load_status(self._current_full_name, path))

    async def _load_status(self, full_name: str, path: str) -> None:
        st = await local_git.git_status(path)
        if full_name == self._current_full_name:
            self._status = st
            self.statusChanged.emit()

    @Slot(str, str)
    def cloneRepo(self, full_name: str, clone_url: str) -> None:
        if not full_name or not clone_url or self._cloning:
            return
        repo_name = full_name.partition("/")[2] or full_name
        dest = str(Path(self._projects_dir).expanduser() / repo_name)

        async def go():
            self._cloning = True
            self._clone_label = f"Cloning {repo_name}…"
            self._error = ""
            self.changed.emit()
            ok, err = await local_git.clone_repo(clone_url, dest)
            self._cloning = False
            self._clone_label = ""
            if not ok:
                self._error = err
                self.changed.emit()
                return
            self.rescan()
            self.done.emit(f"Cloned {full_name} to {dest}")

        self._clone_task = asyncio.ensure_future(go())

    @Slot(str)
    def openTerminal(self, path: str) -> None:
        ok, err = local_git.open_in_terminal(path)
        if not ok:
            self._error = err
            self.changed.emit()

    @Slot(str)
    def openFolder(self, path: str) -> None:
        target = Path(path).expanduser()
        if target.is_dir():
            QDesktopServices.openUrl(QUrl.fromLocalFile(str(target)))

    @Slot()
    def clearError(self) -> None:
        self._error = ""
        self.changed.emit()

    async def settle(self) -> None:
        for t in (self._status_task, self._clone_task):
            if t:
                await asyncio.gather(t, return_exceptions=True)

    projectsDir = Property(str, lambda self: self._projects_dir, _set_projects_dir, notify=changed)
    status = Property("QVariantMap", lambda self: self._status, notify=statusChanged)
    cloning = Property(bool, lambda self: self._cloning, notify=changed)
    cloneLabel = Property(str, lambda self: self._clone_label, notify=changed)
    error = Property(str, lambda self: self._error, notify=changed)
