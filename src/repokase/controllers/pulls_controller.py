"""Repository and cross-repo Pull Requests state, exposed to QML as `Pulls`."""

from __future__ import annotations

import asyncio
import logging

from PySide6.QtCore import Property, QObject, Signal, Slot

from ..api import issues as issues_api
from ..api import pulls as api
from ..api.errors import ApiError, AuthExpired, OrgBlocked
from .auth_controller import AuthController
from .detail_controller import explain
from .repo_controller import RepoController

log = logging.getLogger(__name__)


class PullsController(QObject):
    changed = Signal()
    detailChanged = Signal()
    globalChanged = Signal()
    done = Signal(str)

    def __init__(self, auth: AuthController, repos: RepoController, parent=None):
        super().__init__(parent)
        self._auth = auth
        self._repos = repos

        self._node_id = ""
        self._state_filter = "open"
        self._items: list[dict] = []
        self._loading = False
        self._error = ""

        self._selected_number = 0
        self._current: dict = {}
        self._timeline: list[dict] = []
        self._files: list[dict] = []
        self._checks: list[dict] = []
        self._detail_loading = False
        self._detail_error = ""

        self._busy = ""
        self._global_items: list[dict] = []
        self._global_filter = "review"
        self._global_state = "open"
        self._global_loading = False
        self._global_error = ""

        self._list_task: asyncio.Task | None = None
        self._detail_task: asyncio.Task | None = None
        self._action_task: asyncio.Task | None = None
        self._global_task: asyncio.Task | None = None

        auth.signedOut.connect(self._reset)

    def _reset(self) -> None:
        for t in (self._list_task, self._detail_task, self._action_task, self._global_task):
            if t and not t.done():
                t.cancel()
        self._node_id = ""
        self._items = []
        self._loading = False
        self._error = ""
        self._selected_number = 0
        self._current = {}
        self._timeline = []
        self._files = []
        self._checks = []
        self._detail_loading = False
        self._detail_error = ""
        self._busy = ""
        self._global_items = []
        self._global_loading = False
        self._global_error = ""
        self.changed.emit()
        self.detailChanged.emit()
        self.globalChanged.emit()

    def _repo(self, node_id: str) -> dict | None:
        return self._repos.source.get_repo(node_id)

    def _bump_open_prs(self, node_id: str, delta: int) -> None:
        repo = self._repo(node_id)
        if not repo:
            return
        nxt = max(0, int(repo.get("open_prs") or 0) + delta)
        self._repos.source.update_repo(node_id, open_prs=nxt)
        self._repos.refresh_owners()
        self._repos.repoUpdated.emit(node_id)

    # ------------------------------------------------------------ repo list
    @Slot(str, str)
    def loadRepo(self, node_id: str, state: str = "") -> None:
        repo = self._repo(node_id)
        if not repo:
            return
        if state in ("open", "closed", "all"):
            self._state_filter = state
        switched = node_id != self._node_id
        self._node_id = node_id
        if switched:
            self._items = []
            self._selected_number = 0
            self._current = {}
            self._timeline = []
            self._files = []
            self._checks = []
            self._detail_error = ""
            self.detailChanged.emit()
        if self._list_task and not self._list_task.done():
            self._list_task.cancel()
        self._list_task = asyncio.ensure_future(self._fetch_list(node_id, repo["full_name"], self._state_filter))

    @Slot(str)
    def setStateFilter(self, state: str) -> None:
        if state not in ("open", "closed", "all") or state == self._state_filter:
            return
        self._state_filter = state
        self.changed.emit()
        if self._node_id:
            self.loadRepo(self._node_id, state)

    async def _fetch_list(self, node_id: str, full_name: str, state: str) -> None:
        self._loading = True
        self._error = ""
        self.changed.emit()
        try:
            items = await api.list_pulls(self._auth.api, full_name, state=state)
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
                self._error = explain(exc, "load pull requests", "read")
                self.changed.emit()
            if not isinstance(exc, ApiError):
                log.exception("PR list fetch failed")
            return
        if node_id == self._node_id:
            self._items = items
            self._loading = False
            self.changed.emit()

    # ------------------------------------------------------------ PR detail
    @Slot(str, int)
    def openPull(self, node_id: str, number: int) -> None:
        repo = self._repo(node_id)
        if not repo or number <= 0:
            return
        if node_id != self._node_id:
            self._node_id = node_id
            self._items = []
            self.changed.emit()
        self._selected_number = int(number)
        cached = next((p for p in self._items if p.get("number") == self._selected_number), None)
        self._current = dict(cached) if cached else {"number": self._selected_number, "title": "", "state": "open"}
        self._timeline = []
        self._files = []
        self._checks = []
        self._detail_error = ""
        self.detailChanged.emit()
        if self._detail_task and not self._detail_task.done():
            self._detail_task.cancel()
        self._detail_task = asyncio.ensure_future(self._fetch_detail(node_id, repo["full_name"], self._selected_number))

    @Slot()
    def closePullDetail(self) -> None:
        if self._detail_task and not self._detail_task.done():
            self._detail_task.cancel()
        self._selected_number = 0
        self._current = {}
        self._timeline = []
        self._files = []
        self._checks = []
        self._detail_loading = False
        self._detail_error = ""
        self.detailChanged.emit()

    async def _fetch_detail(self, node_id: str, full_name: str, number: int) -> None:
        self._detail_loading = True
        self._detail_error = ""
        self.detailChanged.emit()
        try:
            pr, comments, reviews, files = await asyncio.gather(
                api.get_pull(self._auth.api, full_name, number),
                issues_api.list_issue_comments(self._auth.api, full_name, number),
                api.list_pull_reviews(self._auth.api, full_name, number),
                api.list_pull_files(self._auth.api, full_name, number),
            )
            checks = []
            if pr.get("head_sha"):
                try:
                    checks = await api.list_check_runs(self._auth.api, full_name, pr["head_sha"])
                except ApiError:
                    checks = []
        except asyncio.CancelledError:
            raise
        except AuthExpired:
            self._detail_loading = False
            self.detailChanged.emit()
            await self._auth.expire_session()
            return
        except Exception as exc:  # noqa: BLE001
            if node_id == self._node_id and number == self._selected_number:
                self._detail_loading = False
                self._detail_error = explain(exc, "load pull request", "read")
                self.detailChanged.emit()
            return
        if node_id == self._node_id and number == self._selected_number:
            timeline = sorted(comments + reviews, key=lambda x: x.get("created_at") or "")
            self._current = pr
            self._timeline = timeline
            self._files = files
            self._checks = checks
            self._detail_loading = False
            self.detailChanged.emit()

    # ------------------------------------------------------------ mutations
    @Slot(str)
    def addComment(self, body: str) -> None:
        repo = self._repo(self._node_id)
        if not repo or not self._selected_number or self._busy:
            return
        num = self._selected_number

        async def go():
            self._busy = "Posting comment…"
            self._detail_error = ""
            self.changed.emit()
            self.detailChanged.emit()
            try:
                comment = await issues_api.add_comment(self._auth.api, repo["full_name"], num, body)
            except AuthExpired:
                self._busy = ""
                self.changed.emit()
                await self._auth.expire_session()
                return
            except (ApiError, OrgBlocked, ValueError) as exc:
                self._busy = ""
                self._detail_error = str(exc) if isinstance(exc, ValueError) else explain(exc, "post comment", "write")
                self.changed.emit()
                self.detailChanged.emit()
                return
            self._busy = ""
            if num == self._selected_number:
                self._timeline = self._timeline + [comment]
                self.detailChanged.emit()
            self.changed.emit()
            self.done.emit("Comment posted")

        self._action_task = asyncio.ensure_future(go())

    @Slot(str, str)
    def submitReview(self, event: str, body: str) -> None:
        repo = self._repo(self._node_id)
        if not repo or not self._selected_number or self._busy:
            return
        num = self._selected_number

        async def go():
            self._busy = "Submitting review…"
            self._detail_error = ""
            self.changed.emit()
            self.detailChanged.emit()
            try:
                rev = await api.submit_review(self._auth.api, repo["full_name"], num, event, body)
            except AuthExpired:
                self._busy = ""
                self.changed.emit()
                await self._auth.expire_session()
                return
            except (ApiError, OrgBlocked, ValueError) as exc:
                self._busy = ""
                self._detail_error = str(exc) if isinstance(exc, ValueError) else explain(exc, "submit review", "write")
                self.changed.emit()
                self.detailChanged.emit()
                return
            self._busy = ""
            if num == self._selected_number:
                self._timeline = self._timeline + [rev]
                self.detailChanged.emit()
            self.changed.emit()
            label = {"APPROVE": "Approved", "REQUEST_CHANGES": "Requested changes on", "COMMENT": "Commented on"}.get(
                event.upper(), "Reviewed"
            )
            self.done.emit(f"{label} PR #{num}")

        self._action_task = asyncio.ensure_future(go())

    @Slot(str, str)
    def mergePull(self, method: str, commit_title: str = "") -> None:
        repo = self._repo(self._node_id)
        if not repo or not self._selected_number or self._busy:
            return
        num = self._selected_number
        node_id = self._node_id

        async def go():
            self._busy = "Merging pull request…"
            self._detail_error = ""
            self.changed.emit()
            self.detailChanged.emit()
            try:
                await api.merge_pull(self._auth.api, repo["full_name"], num, method=method, commit_title=commit_title)
            except AuthExpired:
                self._busy = ""
                self.changed.emit()
                await self._auth.expire_session()
                return
            except (ApiError, OrgBlocked, ValueError) as exc:
                self._busy = ""
                self._detail_error = str(exc) if isinstance(exc, ValueError) else explain(exc, "merge pull request", "write")
                self.changed.emit()
                self.detailChanged.emit()
                return
            self._busy = ""
            if node_id == self._node_id:
                self._current = dict(self._current, state="merged", merged=True)
                if self._state_filter == "open":
                    self._items = [p for p in self._items if p.get("number") != num]
                else:
                    self._items = [self._current if p.get("number") == num else p for p in self._items]
                self.detailChanged.emit()
            self._bump_open_prs(node_id, -1)
            self.changed.emit()
            self.done.emit(f"Merged PR #{num}")

        self._action_task = asyncio.ensure_future(go())

    @Slot(str)
    def setState(self, state: str) -> None:
        repo = self._repo(self._node_id)
        if not repo or not self._selected_number or self._busy:
            return
        num = self._selected_number
        node_id = self._node_id
        was_open = self._current.get("state") == "open"

        async def go():
            self._busy = "Closing PR…" if state == "closed" else "Reopening PR…"
            self._detail_error = ""
            self.changed.emit()
            self.detailChanged.emit()
            try:
                updated = await api.set_pull_state(self._auth.api, repo["full_name"], num, state)
            except AuthExpired:
                self._busy = ""
                self.changed.emit()
                await self._auth.expire_session()
                return
            except (ApiError, OrgBlocked, ValueError) as exc:
                self._busy = ""
                self._detail_error = str(exc) if isinstance(exc, ValueError) else explain(exc, "update pull request", "write")
                self.changed.emit()
                self.detailChanged.emit()
                return
            self._busy = ""
            if node_id == self._node_id:
                self._current = updated
                if self._state_filter != "all" and updated["state"] != self._state_filter:
                    self._items = [p for p in self._items if p.get("number") != num]
                else:
                    self._items = [updated if p.get("number") == num else p for p in self._items]
                self.detailChanged.emit()
            now_open = updated["state"] == "open"
            if was_open != now_open:
                self._bump_open_prs(node_id, +1 if now_open else -1)
            self.changed.emit()
            self.done.emit(f"{'Closed' if state == 'closed' else 'Reopened'} PR #{num}")

        self._action_task = asyncio.ensure_future(go())

    # --------------------------------------------------------- global view
    @Slot(str, str)
    def loadGlobal(self, filter_kind: str = "", state: str = "") -> None:
        if filter_kind in ("review", "created", "involved", "assigned"):
            self._global_filter = filter_kind
        if state in ("open", "closed"):
            self._global_state = state
        if self._global_task and not self._global_task.done():
            self._global_task.cancel()
        login = self._auth.property("login") or ""
        if not login:
            return
        self._global_task = asyncio.ensure_future(self._fetch_global(login, self._global_filter, self._global_state))

    async def _fetch_global(self, login: str, filter_kind: str, state: str) -> None:
        self._global_loading = True
        self._global_error = ""
        self.globalChanged.emit()
        try:
            items = await issues_api.search_user_items(
                self._auth.api, login, is_pr=True, filter_kind=filter_kind, state=state
            )
        except asyncio.CancelledError:
            raise
        except AuthExpired:
            self._global_loading = False
            self.globalChanged.emit()
            await self._auth.expire_session()
            return
        except Exception as exc:  # noqa: BLE001
            self._global_loading = False
            self._global_error = explain(exc, "load pull requests", "read")
            self.globalChanged.emit()
            return
        self._global_items = items
        self._global_loading = False
        self.globalChanged.emit()

    @Slot()
    def clearError(self) -> None:
        self._error = ""
        self._detail_error = ""
        self._global_error = ""
        self.changed.emit()
        self.detailChanged.emit()
        self.globalChanged.emit()

    async def settle(self) -> None:
        for t in (self._list_task, self._detail_task, self._action_task, self._global_task):
            if t:
                await asyncio.gather(t, return_exceptions=True)

    nodeId = Property(str, lambda self: self._node_id, notify=changed)
    stateFilter = Property(str, lambda self: self._state_filter, notify=changed)
    items = Property("QVariantList", lambda self: self._items, notify=changed)
    loading = Property(bool, lambda self: self._loading, notify=changed)
    error = Property(str, lambda self: self._error, notify=changed)
    busy = Property(bool, lambda self: bool(self._busy), notify=changed)
    busyLabel = Property(str, lambda self: self._busy, notify=changed)

    selectedNumber = Property(int, lambda self: self._selected_number, notify=detailChanged)
    current = Property("QVariantMap", lambda self: self._current, notify=detailChanged)
    timeline = Property("QVariantList", lambda self: self._timeline, notify=detailChanged)
    files = Property("QVariantList", lambda self: self._files, notify=detailChanged)
    checks = Property("QVariantList", lambda self: self._checks, notify=detailChanged)
    detailLoading = Property(bool, lambda self: self._detail_loading, notify=detailChanged)
    detailError = Property(str, lambda self: self._detail_error, notify=detailChanged)

    globalItems = Property("QVariantList", lambda self: self._global_items, notify=globalChanged)
    globalFilter = Property(str, lambda self: self._global_filter, notify=globalChanged)
    globalState = Property(str, lambda self: self._global_state, notify=globalChanged)
    globalLoading = Property(bool, lambda self: self._global_loading, notify=globalChanged)
    globalError = Property(str, lambda self: self._global_error, notify=globalChanged)
