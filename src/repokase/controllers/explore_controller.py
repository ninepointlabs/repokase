"""Starred repositories, global GitHub search, starring and forking (`Explore` singleton)."""

from __future__ import annotations

import asyncio
import logging

from PySide6.QtCore import Property, QObject, Signal, Slot

from ..api import explore as api
from ..api.errors import ApiError, AuthExpired, OrgBlocked
from ..cache import store
from .auth_controller import AuthController
from .detail_controller import DetailController, explain
from .repo_controller import RepoController

log = logging.getLogger(__name__)


class ExploreController(QObject):
    changed = Signal()
    searchChanged = Signal()
    starChanged = Signal()
    done = Signal(str)
    forked = Signal(str)  # node_id of the new fork

    def __init__(self, auth: AuthController, repos: RepoController, detail: DetailController, parent=None):
        super().__init__(parent)
        self._auth = auth
        self._repos = repos
        self._detail = detail

        self._starred: list[dict] = []
        self._starred_set: set[str] = set()
        self._starred_loading = False
        self._starred_loaded = False
        self._starred_error = ""

        self._search_query = ""
        self._search_sort = ""  # "" (best match) | stars | updated | forks
        self._search_total = 0
        self._search_items: list[dict] = []
        self._search_loading = False
        self._search_error = ""

        self._busy = False
        self._current_full_name = ""
        self._current_starred = False

        self._starred_task: asyncio.Task | None = None
        self._search_task: asyncio.Task | None = None
        self._check_task: asyncio.Task | None = None
        self._action_task: asyncio.Task | None = None

        auth.signedOut.connect(self._reset)
        detail.changed.connect(self._on_detail_changed)

    def _reset(self) -> None:
        for t in (self._starred_task, self._search_task, self._check_task, self._action_task):
            if t and not t.done():
                t.cancel()
        self._starred = []
        self._starred_set = set()
        self._starred_loading = False
        self._starred_loaded = False
        self._starred_error = ""
        self._search_query = ""
        self._search_total = 0
        self._search_items = []
        self._search_loading = False
        self._search_error = ""
        self._busy = False
        self._current_full_name = ""
        self._current_starred = False
        self.changed.emit()
        self.searchChanged.emit()
        self.starChanged.emit()

    def _on_detail_changed(self) -> None:
        full = (self._detail.property("repo") or {}).get("full_name") or ""
        if full == self._current_full_name:
            return
        self._current_full_name = full
        if self._check_task and not self._check_task.done():
            self._check_task.cancel()
        if not full:
            self._current_starred = False
            self.starChanged.emit()
            return
        low = full.lower()
        if self._starred_loaded:
            self._current_starred = low in self._starred_set
            self.starChanged.emit()
        else:
            self._current_starred = low in self._starred_set
            self.starChanged.emit()
            self._check_task = asyncio.ensure_future(self._check_star(full))

    async def _check_star(self, full_name: str) -> None:
        try:
            starred = await api.is_starred(self._auth.api, full_name)
        except (asyncio.CancelledError, ApiError, AuthExpired):
            return
        if full_name == self._current_full_name:
            self._current_starred = starred
            if starred:
                self._starred_set.add(full_name.lower())
            else:
                self._starred_set.discard(full_name.lower())
            self.starChanged.emit()

    # ------------------------------------------------------------- starred
    @Slot()
    def loadStarred(self) -> None:
        if self._auth.account_id is None:
            return
        if self._starred_task and not self._starred_task.done():
            self._starred_task.cancel()
        self._starred_task = asyncio.ensure_future(self._fetch_starred())

    async def _fetch_starred(self) -> None:
        self._starred_loading = True
        self._starred_error = ""
        self.changed.emit()
        try:
            items = await api.list_starred(self._auth.api)
        except asyncio.CancelledError:
            raise
        except AuthExpired:
            self._starred_loading = False
            self.changed.emit()
            await self._auth.expire_session()
            return
        except Exception as exc:  # noqa: BLE001
            self._starred_loading = False
            self._starred_error = explain(exc, "load starred repositories", "read")
            self.changed.emit()
            return
        self._starred = items
        self._starred_set = {r["full_name"].lower() for r in items if r.get("full_name")}
        self._starred_loading = False
        self._starred_loaded = True
        if self._current_full_name:
            self._current_starred = self._current_full_name.lower() in self._starred_set
            self.starChanged.emit()
        self.changed.emit()

    @Slot(str, result=bool)
    def isStarred(self, full_name: str) -> bool:
        return (full_name or "").lower() in self._starred_set

    @Slot(str)
    def toggleStar(self, full_name: str) -> None:
        if not full_name or self._busy:
            return
        low = full_name.lower()
        target = low not in self._starred_set

        async def go():
            self._busy = True
            self.changed.emit()
            try:
                await api.set_starred(self._auth.api, full_name, target)
            except AuthExpired:
                self._busy = False
                self.changed.emit()
                await self._auth.expire_session()
                return
            except (ApiError, OrgBlocked) as exc:
                self._busy = False
                self._starred_error = explain(exc, "star repository" if target else "unstar repository", "user")
                self.changed.emit()
                return
            self._busy = False
            if target:
                self._starred_set.add(low)
            else:
                self._starred_set.discard(low)
                self._starred = [r for r in self._starred if r.get("full_name", "").lower() != low]
            # Update star count if this repo is in our local repo model
            nid = self._repos.nodeIdFor(full_name)
            if nid:
                repo = self._repos.source.get_repo(nid)
                if repo:
                    stars = max(0, int(repo.get("stargazers") or 0) + (1 if target else -1))
                    self._repos.source.update_repo(nid, stargazers=stars)
                    self._repos.repoUpdated.emit(nid)
            if full_name.lower() == self._current_full_name.lower():
                self._current_starred = target
            self.starChanged.emit()
            self.changed.emit()
            self.searchChanged.emit()
            self.done.emit(f"{'Starred' if target else 'Unstarred'} {full_name}")

        self._action_task = asyncio.ensure_future(go())

    # -------------------------------------------------------------- search
    @Slot(str, str)
    def search(self, query: str, sort: str = "") -> None:
        q = (query or "").strip()
        self._search_query = q
        if sort in ("", "stars", "updated", "forks"):
            self._search_sort = sort
        if self._search_task and not self._search_task.done():
            self._search_task.cancel()
        if not q:
            self._search_items = []
            self._search_total = 0
            self._search_error = ""
            self.searchChanged.emit()
            return
        self._search_task = asyncio.ensure_future(self._run_search(q, self._search_sort))

    async def _run_search(self, query: str, sort: str) -> None:
        self._search_loading = True
        self._search_error = ""
        self.searchChanged.emit()
        try:
            res = await api.search_repositories(self._auth.api, query, sort=sort)
        except asyncio.CancelledError:
            raise
        except AuthExpired:
            self._search_loading = False
            self.searchChanged.emit()
            await self._auth.expire_session()
            return
        except Exception as exc:  # noqa: BLE001
            self._search_loading = False
            self._search_error = explain(exc, "search GitHub repositories", "read")
            self.searchChanged.emit()
            return
        self._search_total = res["total_count"]
        self._search_items = res["items"]
        self._search_loading = False
        self.searchChanged.emit()

    # ---------------------------------------------------------------- fork
    @Slot(str)
    def forkRepo(self, full_name: str) -> None:
        if not full_name or self._busy:
            return

        async def go():
            self._busy = True
            self._search_error = ""
            self.changed.emit()
            self.searchChanged.emit()
            try:
                new_repo = await api.fork_repo(self._auth.api, full_name)
            except AuthExpired:
                self._busy = False
                self.changed.emit()
                await self._auth.expire_session()
                return
            except (ApiError, OrgBlocked) as exc:
                self._busy = False
                self._search_error = explain(exc, "fork repository", "repo")
                self.changed.emit()
                self.searchChanged.emit()
                return
            self._busy = False
            account_id = self._auth.account_id
            if account_id is not None and new_repo.get("node_id"):
                store.upsert_repo(self._repos.conn, account_id, new_repo)
                self._repos.source.add_repo(new_repo)
                self._repos.refresh_owners()
                self._repos.reposReloaded.emit()
                self.forked.emit(new_repo["node_id"])
            self.changed.emit()
            self.done.emit(f"Forked {full_name}")

        self._action_task = asyncio.ensure_future(go())

    async def settle(self) -> None:
        for t in (self._starred_task, self._search_task, self._check_task, self._action_task):
            if t:
                await asyncio.gather(t, return_exceptions=True)

    starred = Property("QVariantList", lambda self: self._starred, notify=changed)
    starredLoading = Property(bool, lambda self: self._starred_loading, notify=changed)
    starredLoaded = Property(bool, lambda self: self._starred_loaded, notify=changed)
    starredError = Property(str, lambda self: self._starred_error, notify=changed)
    busy = Property(bool, lambda self: self._busy, notify=changed)
    currentStarred = Property(bool, lambda self: self._current_starred, notify=starChanged)

    searchQuery = Property(str, lambda self: self._search_query, notify=searchChanged)
    searchSort = Property(str, lambda self: self._search_sort, notify=searchChanged)
    searchTotal = Property(int, lambda self: self._search_total, notify=searchChanged)
    searchItems = Property("QVariantList", lambda self: self._search_items, notify=searchChanged)
    searchLoading = Property(bool, lambda self: self._search_loading, notify=searchChanged)
    searchError = Property(str, lambda self: self._search_error, notify=searchChanged)
