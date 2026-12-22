"""Repository Releases state, exposed to QML as `Releases`."""

from __future__ import annotations

import asyncio
import logging

from PySide6.QtCore import Property, QObject, QUrl, Signal, Slot
from PySide6.QtGui import QDesktopServices

from ..api import releases as api
from ..api.errors import ApiError, AuthExpired, OrgBlocked
from .auth_controller import AuthController
from .detail_controller import explain
from .repo_controller import RepoController

log = logging.getLogger(__name__)


class ReleasesController(QObject):
    changed = Signal()
    done = Signal(str)

    def __init__(self, auth: AuthController, repos: RepoController, parent=None):
        super().__init__(parent)
        self._auth = auth
        self._repos = repos
        self._node_id = ""
        self._items: list[dict] = []
        self._loading = False
        self._busy = False
        self._error = ""
        self._list_task: asyncio.Task | None = None
        self._action_task: asyncio.Task | None = None
        auth.signedOut.connect(self._reset)

    def _reset(self) -> None:
        for t in (self._list_task, self._action_task):
            if t and not t.done():
                t.cancel()
        self._node_id = ""
        self._items = []
        self._loading = False
        self._busy = False
        self._error = ""
        self.changed.emit()

    def _repo(self, node_id: str) -> dict | None:
        return self._repos.source.get_repo(node_id)

    @Slot(str)
    def loadRepo(self, node_id: str) -> None:
        repo = self._repo(node_id)
        if not repo:
            return
        if self._list_task and not self._list_task.done():
            self._list_task.cancel()
        if node_id != self._node_id:
            self._items = []
        self._node_id = node_id
        self._list_task = asyncio.ensure_future(self._fetch(node_id, repo["full_name"]))

    async def _fetch(self, node_id: str, full_name: str) -> None:
        self._loading = True
        self._error = ""
        self.changed.emit()
        try:
            items = await api.list_releases(self._auth.api, full_name)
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
                self._error = explain(exc, "load releases", "read")
                self.changed.emit()
            return
        if node_id == self._node_id:
            self._items = items
            self._loading = False
            self.changed.emit()

    @Slot(str, str, str, str, str, bool, bool, bool)
    def createRelease(
        self,
        node_id: str,
        tag: str,
        target: str,
        name: str,
        body: str,
        draft: bool,
        prerelease: bool,
        generate_notes: bool,
    ) -> None:
        repo = self._repo(node_id)
        if not repo or self._busy:
            return

        async def go():
            self._busy = True
            self._error = ""
            self.changed.emit()
            try:
                created = await api.create_release(
                    self._auth.api,
                    repo["full_name"],
                    tag,
                    target_commitish=target,
                    name=name,
                    body=body,
                    draft=draft,
                    prerelease=prerelease,
                    generate_notes=generate_notes,
                )
            except AuthExpired:
                self._busy = False
                self.changed.emit()
                await self._auth.expire_session()
                return
            except (ApiError, OrgBlocked, ValueError) as exc:
                self._busy = False
                self._error = str(exc) if isinstance(exc, ValueError) else explain(exc, "create release", "write")
                self.changed.emit()
                return
            self._busy = False
            if node_id == self._node_id:
                self._items = [created] + [r for r in self._items if r.get("id") != created["id"]]
            self.changed.emit()
            self.done.emit(f"{'Drafted' if draft else 'Published'} release {created['tag_name']}")

        self._action_task = asyncio.ensure_future(go())

    @Slot(str, int)
    def deleteRelease(self, node_id: str, release_id: int) -> None:
        repo = self._repo(node_id)
        if not repo or self._busy or release_id <= 0:
            return

        async def go():
            self._busy = True
            self._error = ""
            self.changed.emit()
            try:
                await api.delete_release(self._auth.api, repo["full_name"], release_id)
            except AuthExpired:
                self._busy = False
                self.changed.emit()
                await self._auth.expire_session()
                return
            except (ApiError, OrgBlocked) as exc:
                self._busy = False
                self._error = explain(exc, "delete release", "write")
                self.changed.emit()
                return
            self._busy = False
            if node_id == self._node_id:
                self._items = [r for r in self._items if r.get("id") != release_id]
            self.changed.emit()
            self.done.emit("Release deleted")

        self._action_task = asyncio.ensure_future(go())

    @Slot(str)
    def openAsset(self, url: str) -> None:
        if url.startswith("https://github.com/"):
            QDesktopServices.openUrl(QUrl(url))

    async def settle(self) -> None:
        for t in (self._list_task, self._action_task):
            if t:
                await asyncio.gather(t, return_exceptions=True)

    nodeId = Property(str, lambda self: self._node_id, notify=changed)
    items = Property("QVariantList", lambda self: self._items, notify=changed)
    loading = Property(bool, lambda self: self._loading, notify=changed)
    busy = Property(bool, lambda self: self._busy, notify=changed)
    error = Property(str, lambda self: self._error, notify=changed)
