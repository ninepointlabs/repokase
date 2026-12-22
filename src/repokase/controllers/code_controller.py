"""Repository Code browser & Commits history, exposed to QML as `Code`."""

from __future__ import annotations

import asyncio
import logging

from PySide6.QtCore import Property, QObject, Signal, Slot

from ..api import code as api
from ..api.errors import ApiError, AuthExpired
from .auth_controller import AuthController
from .detail_controller import explain
from .repo_controller import RepoController

log = logging.getLogger(__name__)


class CodeController(QObject):
    changed = Signal()
    fileChanged = Signal()
    commitsChanged = Signal()

    def __init__(self, auth: AuthController, repos: RepoController, parent=None):
        super().__init__(parent)
        self._auth = auth
        self._repos = repos

        self._node_id = ""
        self._ref = ""
        self._branches: list[str] = []
        self._tags: list[str] = []
        self._path = ""
        self._entries: list[dict] = []
        self._loading = False
        self._error = ""

        self._file: dict = {}
        self._file_loading = False
        self._file_error = ""

        self._commits: list[dict] = []
        self._commits_loading = False
        self._commits_error = ""
        self._selected_commit: dict = {}
        self._commit_loading = False

        self._refs_task: asyncio.Task | None = None
        self._dir_task: asyncio.Task | None = None
        self._file_task: asyncio.Task | None = None
        self._commits_task: asyncio.Task | None = None
        self._commit_task: asyncio.Task | None = None

        auth.signedOut.connect(self._reset)

    def _cancel_all(self) -> None:
        for t in (self._refs_task, self._dir_task, self._file_task, self._commits_task, self._commit_task):
            if t and not t.done():
                t.cancel()

    def _reset(self) -> None:
        self._cancel_all()
        self._node_id = ""
        self._ref = ""
        self._branches = []
        self._tags = []
        self._path = ""
        self._entries = []
        self._loading = False
        self._error = ""
        self._file = {}
        self._file_loading = False
        self._file_error = ""
        self._commits = []
        self._commits_loading = False
        self._commits_error = ""
        self._selected_commit = {}
        self._commit_loading = False
        self.changed.emit()
        self.fileChanged.emit()
        self.commitsChanged.emit()

    def _repo(self, node_id: str) -> dict | None:
        return self._repos.source.get_repo(node_id)

    @Slot(str)
    def loadRepo(self, node_id: str) -> None:
        repo = self._repo(node_id)
        if not repo:
            return
        self._cancel_all()
        self._node_id = node_id
        default_branch = repo.get("default_branch") or "main"
        self._ref = default_branch
        self._branches = [default_branch]
        self._tags = []
        self._path = ""
        self._entries = []
        self._error = ""
        self._file = {}
        self._file_error = ""
        self._file_loading = False
        self._commits = []
        self._commits_error = ""
        self._selected_commit = {}
        self.changed.emit()
        self.fileChanged.emit()
        self.commitsChanged.emit()
        self._refs_task = asyncio.ensure_future(self._fetch_refs(node_id, repo["full_name"], default_branch))
        self._dir_task = asyncio.ensure_future(self._fetch_dir(node_id, repo["full_name"], "", default_branch))

    async def _fetch_refs(self, node_id: str, full_name: str, default_branch: str) -> None:
        try:
            branches, tags = await asyncio.gather(
                api.list_branches(self._auth.api, full_name),
                api.list_tags(self._auth.api, full_name),
            )
        except (asyncio.CancelledError, ApiError, AuthExpired):
            return
        if node_id != self._node_id:
            return
        ordered = [default_branch] + [b for b in branches if b != default_branch] if default_branch else branches
        self._branches = ordered
        self._tags = tags
        self.changed.emit()

    @Slot(str)
    def setRef(self, ref: str) -> None:
        repo = self._repo(self._node_id)
        if not repo or not ref or ref == self._ref:
            return
        self._ref = ref
        self._path = ""
        self._file = {}
        self._file_error = ""
        self._selected_commit = {}
        self._commits = []
        self.changed.emit()
        self.fileChanged.emit()
        self.commitsChanged.emit()
        self.openDir("")

    @Slot(str)
    def openDir(self, path: str) -> None:
        repo = self._repo(self._node_id)
        if not repo:
            return
        if self._dir_task and not self._dir_task.done():
            self._dir_task.cancel()
        clean = (path or "").strip("/")
        self._path = clean
        self._file = {}
        self._file_error = ""
        self._file_loading = False
        self.fileChanged.emit()
        self._dir_task = asyncio.ensure_future(self._fetch_dir(self._node_id, repo["full_name"], clean, self._ref))

    @Slot()
    def goUp(self) -> None:
        if self._file:
            self.closeFile()
            return
        if not self._path:
            return
        parent = self._path.rsplit("/", 1)[0] if "/" in self._path else ""
        self.openDir(parent)

    async def _fetch_dir(self, node_id: str, full_name: str, path: str, ref: str) -> None:
        self._loading = True
        self._error = ""
        self.changed.emit()
        try:
            entries = await api.list_directory(self._auth.api, full_name, path, ref)
        except asyncio.CancelledError:
            raise
        except AuthExpired:
            self._loading = False
            self.changed.emit()
            await self._auth.expire_session()
            return
        except Exception as exc:  # noqa: BLE001
            if node_id == self._node_id:
                self._loading = False
                self._error = explain(exc, "load repository files", "read")
                self.changed.emit()
            return
        if node_id == self._node_id and path == self._path:
            self._entries = entries
            self._loading = False
            self.changed.emit()

    @Slot(str)
    def openFile(self, path: str) -> None:
        repo = self._repo(self._node_id)
        if not repo or not path:
            return
        if self._file_task and not self._file_task.done():
            self._file_task.cancel()
        self._file = {"name": path.rsplit("/", 1)[-1], "path": path, "content": ""}
        self._file_error = ""
        self.fileChanged.emit()
        self._file_task = asyncio.ensure_future(self._fetch_file(self._node_id, repo["full_name"], path, self._ref))

    @Slot()
    def closeFile(self) -> None:
        if self._file_task and not self._file_task.done():
            self._file_task.cancel()
        self._file = {}
        self._file_loading = False
        self._file_error = ""
        self.fileChanged.emit()

    async def _fetch_file(self, node_id: str, full_name: str, path: str, ref: str) -> None:
        self._file_loading = True
        self._file_error = ""
        self.fileChanged.emit()
        try:
            doc = await api.fetch_file(self._auth.api, full_name, path, ref)
        except asyncio.CancelledError:
            raise
        except AuthExpired:
            self._file_loading = False
            self.fileChanged.emit()
            await self._auth.expire_session()
            return
        except Exception as exc:  # noqa: BLE001
            if node_id == self._node_id:
                self._file_loading = False
                self._file_error = explain(exc, "load file", "read")
                self.fileChanged.emit()
            return
        if node_id == self._node_id:
            self._file = doc
            self._file_loading = False
            self.fileChanged.emit()

    # ------------------------------------------------------------- commits
    @Slot()
    def loadCommits(self) -> None:
        repo = self._repo(self._node_id)
        if not repo:
            return
        if self._commits_task and not self._commits_task.done():
            self._commits_task.cancel()
        self._commits_task = asyncio.ensure_future(self._fetch_commits(self._node_id, repo["full_name"], self._ref))

    async def _fetch_commits(self, node_id: str, full_name: str, ref: str) -> None:
        self._commits_loading = True
        self._commits_error = ""
        self.commitsChanged.emit()
        try:
            commits = await api.list_commits(self._auth.api, full_name, ref)
        except asyncio.CancelledError:
            raise
        except AuthExpired:
            self._commits_loading = False
            self.commitsChanged.emit()
            await self._auth.expire_session()
            return
        except Exception as exc:  # noqa: BLE001
            if node_id == self._node_id:
                self._commits_loading = False
                self._commits_error = explain(exc, "load commits", "read")
                self.commitsChanged.emit()
            return
        if node_id == self._node_id:
            self._commits = commits
            self._commits_loading = False
            self.commitsChanged.emit()

    @Slot(str)
    def openCommit(self, sha: str) -> None:
        repo = self._repo(self._node_id)
        if not repo or not sha:
            return
        if self._commit_task and not self._commit_task.done():
            self._commit_task.cancel()
        cached = next((c for c in self._commits if c.get("sha") == sha), None)
        self._selected_commit = dict(cached) if cached else {"sha": sha, "short_sha": sha[:7], "subject": "", "files": []}
        self.commitsChanged.emit()
        self._commit_task = asyncio.ensure_future(self._fetch_commit(self._node_id, repo["full_name"], sha))

    @Slot()
    def closeCommit(self) -> None:
        if self._commit_task and not self._commit_task.done():
            self._commit_task.cancel()
        self._selected_commit = {}
        self._commit_loading = False
        self.commitsChanged.emit()

    async def _fetch_commit(self, node_id: str, full_name: str, sha: str) -> None:
        self._commit_loading = True
        self._commits_error = ""
        self.commitsChanged.emit()
        try:
            commit = await api.get_commit(self._auth.api, full_name, sha)
        except asyncio.CancelledError:
            raise
        except AuthExpired:
            self._commit_loading = False
            self.commitsChanged.emit()
            await self._auth.expire_session()
            return
        except Exception as exc:  # noqa: BLE001
            if node_id == self._node_id:
                self._commit_loading = False
                self._commits_error = explain(exc, "load commit diff", "read")
                self.commitsChanged.emit()
            return
        if node_id == self._node_id and self._selected_commit.get("sha") == sha:
            self._selected_commit = commit
            self._commit_loading = False
            self.commitsChanged.emit()

    async def settle(self) -> None:
        for t in (self._refs_task, self._dir_task, self._file_task, self._commits_task, self._commit_task):
            if t:
                await asyncio.gather(t, return_exceptions=True)

    nodeId = Property(str, lambda self: self._node_id, notify=changed)
    ref = Property(str, lambda self: self._ref, notify=changed)
    branches = Property("QVariantList", lambda self: self._branches, notify=changed)
    tags = Property("QVariantList", lambda self: self._tags, notify=changed)
    path = Property(str, lambda self: self._path, notify=changed)
    entries = Property("QVariantList", lambda self: self._entries, notify=changed)
    loading = Property(bool, lambda self: self._loading, notify=changed)
    error = Property(str, lambda self: self._error, notify=changed)

    hasFile = Property(bool, lambda self: bool(self._file), notify=fileChanged)
    file = Property("QVariantMap", lambda self: self._file, notify=fileChanged)
    fileLoading = Property(bool, lambda self: self._file_loading, notify=fileChanged)
    fileError = Property(str, lambda self: self._file_error, notify=fileChanged)

    commits = Property("QVariantList", lambda self: self._commits, notify=commitsChanged)
    commitsLoading = Property(bool, lambda self: self._commits_loading, notify=commitsChanged)
    commitsError = Property(str, lambda self: self._commits_error, notify=commitsChanged)
    hasCommit = Property(bool, lambda self: bool(self._selected_commit), notify=commitsChanged)
    selectedCommit = Property("QVariantMap", lambda self: self._selected_commit, notify=commitsChanged)
    commitLoading = Property(bool, lambda self: self._commit_loading, notify=commitsChanged)
