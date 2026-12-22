"""Repository and cross-repo Issues state, exposed to QML as `Issues`."""

from __future__ import annotations

import asyncio
import logging

from PySide6.QtCore import Property, QObject, Signal, Slot

from ..api import issues as api
from ..api.errors import ApiError, AuthExpired, OrgBlocked
from .auth_controller import AuthController
from .detail_controller import explain
from .repo_controller import RepoController

log = logging.getLogger(__name__)


class IssuesController(QObject):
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
        self._labels: list[dict] = []
        self._loading = False
        self._error = ""

        self._selected_number = 0
        self._current: dict = {}
        self._comments: list[dict] = []
        self._detail_loading = False
        self._detail_error = ""

        self._busy = ""
        self._global_items: list[dict] = []
        self._global_filter = "involved"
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
        self._labels = []
        self._loading = False
        self._error = ""
        self._selected_number = 0
        self._current = {}
        self._comments = []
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

    def _bump_open_count(self, node_id: str, delta: int) -> None:
        repo = self._repo(node_id)
        if not repo:
            return
        nxt = max(0, int(repo.get("open_issues") or 0) + delta)
        self._repos.source.update_repo(node_id, open_issues=nxt)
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
            self._labels = []
            self._selected_number = 0
            self._current = {}
            self._comments = []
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
            items = await api.list_issues(self._auth.api, full_name, state=state)
            try:
                labels = await api.list_labels(self._auth.api, full_name)
            except ApiError:
                labels = self._labels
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
                self._error = explain(exc, "load issues", "read")
                self.changed.emit()
            if not isinstance(exc, ApiError):
                log.exception("Issue list fetch failed")
            return
        if node_id == self._node_id:
            self._items = items
            self._labels = labels
            self._loading = False
            self.changed.emit()

    # --------------------------------------------------------- issue detail
    @Slot(str, int)
    def openIssue(self, node_id: str, number: int) -> None:
        repo = self._repo(node_id)
        if not repo or number <= 0:
            return
        if node_id != self._node_id:
            self._node_id = node_id
            self._items = []
            self.changed.emit()
        self._selected_number = int(number)
        cached = next((i for i in self._items if i.get("number") == self._selected_number), None)
        self._current = dict(cached) if cached else {"number": self._selected_number, "title": "", "state": "open"}
        self._comments = []
        self._detail_error = ""
        self.detailChanged.emit()
        if self._detail_task and not self._detail_task.done():
            self._detail_task.cancel()
        self._detail_task = asyncio.ensure_future(self._fetch_detail(node_id, repo["full_name"], self._selected_number))

    @Slot()
    def closeIssueDetail(self) -> None:
        if self._detail_task and not self._detail_task.done():
            self._detail_task.cancel()
        self._selected_number = 0
        self._current = {}
        self._comments = []
        self._detail_loading = False
        self._detail_error = ""
        self.detailChanged.emit()

    async def _fetch_detail(self, node_id: str, full_name: str, number: int) -> None:
        self._detail_loading = True
        self._detail_error = ""
        self.detailChanged.emit()
        try:
            issue, comments = await asyncio.gather(
                api.get_issue(self._auth.api, full_name, number),
                api.list_issue_comments(self._auth.api, full_name, number),
            )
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
                self._detail_error = explain(exc, "load issue", "read")
                self.detailChanged.emit()
            return
        if node_id == self._node_id and number == self._selected_number:
            self._current = issue
            self._comments = comments
            self._detail_loading = False
            self.detailChanged.emit()

    # ------------------------------------------------------------ mutations
    @Slot(str, str, str, "QVariantList")
    def createIssue(self, node_id: str, title: str, body: str, labels: list) -> None:
        repo = self._repo(node_id)
        if not repo or self._busy:
            return

        async def go():
            self._busy = "Creating issue…"
            self._error = ""
            self.changed.emit()
            try:
                created = await api.create_issue(
                    self._auth.api, repo["full_name"], title, body=body, labels=[str(l) for l in (labels or [])]
                )
            except AuthExpired:
                self._busy = ""
                self.changed.emit()
                await self._auth.expire_session()
                return
            except (ApiError, OrgBlocked, ValueError) as exc:
                self._busy = ""
                self._error = str(exc) if isinstance(exc, ValueError) else explain(exc, "create issue", "write")
                self.changed.emit()
                return
            self._busy = ""
            if node_id == self._node_id:
                self._items = [created] + [i for i in self._items if i.get("number") != created["number"]]
                self._selected_number = created["number"]
                self._current = created
                self._comments = []
                self.detailChanged.emit()
            self._bump_open_count(node_id, +1)
            self.changed.emit()
            self.done.emit(f"Created issue #{created['number']}")

        self._action_task = asyncio.ensure_future(go())

    @Slot(str)
    def addComment(self, body: str) -> None:
        repo = self._repo(self._node_id)
        if not repo or not self._selected_number or self._busy:
            return
        num = self._selected_number

        async def go():
            self._busy = "Posting comment…"
            self._detail_error = ""
            self.detailChanged.emit()
            self.changed.emit()
            try:
                comment = await api.add_comment(self._auth.api, repo["full_name"], num, body)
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
                self._comments = self._comments + [comment]
                self._current = dict(self._current, comments=int(self._current.get("comments") or 0) + 1)
                self.detailChanged.emit()
            self.changed.emit()
            self.done.emit("Comment posted")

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
            self._busy = "Closing issue…" if state == "closed" else "Reopening issue…"
            self._detail_error = ""
            self.changed.emit()
            self.detailChanged.emit()
            try:
                updated = await api.set_issue_state(self._auth.api, repo["full_name"], num, state)
            except AuthExpired:
                self._busy = ""
                self.changed.emit()
                await self._auth.expire_session()
                return
            except (ApiError, OrgBlocked, ValueError) as exc:
                self._busy = ""
                self._detail_error = str(exc) if isinstance(exc, ValueError) else explain(exc, "update issue", "write")
                self.changed.emit()
                self.detailChanged.emit()
                return
            self._busy = ""
            if node_id == self._node_id:
                self._current = updated
                if self._state_filter != "all" and updated["state"] != self._state_filter:
                    self._items = [i for i in self._items if i.get("number") != num]
                else:
                    self._items = [updated if i.get("number") == num else i for i in self._items]
                self.detailChanged.emit()
            now_open = updated["state"] == "open"
            if was_open != now_open:
                self._bump_open_count(node_id, +1 if now_open else -1)
            self.changed.emit()
            self.done.emit(f"{'Closed' if state == 'closed' else 'Reopened'} issue #{num}")

        self._action_task = asyncio.ensure_future(go())

    # --------------------------------------------------------- global view
    @Slot(str, str)
    def loadGlobal(self, filter_kind: str = "", state: str = "") -> None:
        if filter_kind in ("involved", "assigned", "created", "mentioned"):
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
            items = await api.search_user_items(self._auth.api, login, is_pr=False, filter_kind=filter_kind, state=state)
        except asyncio.CancelledError:
            raise
        except AuthExpired:
            self._global_loading = False
            self.globalChanged.emit()
            await self._auth.expire_session()
            return
        except Exception as exc:  # noqa: BLE001
            self._global_loading = False
            self._global_error = explain(exc, "load your issues", "read")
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
    labels = Property("QVariantList", lambda self: self._labels, notify=changed)
    loading = Property(bool, lambda self: self._loading, notify=changed)
    error = Property(str, lambda self: self._error, notify=changed)
    busy = Property(bool, lambda self: bool(self._busy), notify=changed)
    busyLabel = Property(str, lambda self: self._busy, notify=changed)

    selectedNumber = Property(int, lambda self: self._selected_number, notify=detailChanged)
    current = Property("QVariantMap", lambda self: self._current, notify=detailChanged)
    comments = Property("QVariantList", lambda self: self._comments, notify=detailChanged)
    detailLoading = Property(bool, lambda self: self._detail_loading, notify=detailChanged)
    detailError = Property(str, lambda self: self._detail_error, notify=detailChanged)

    globalItems = Property("QVariantList", lambda self: self._global_items, notify=globalChanged)
    globalFilter = Property(str, lambda self: self._global_filter, notify=globalChanged)
    globalState = Property(str, lambda self: self._global_state, notify=globalChanged)
    globalLoading = Property(bool, lambda self: self._global_loading, notify=globalChanged)
    globalError = Property(str, lambda self: self._global_error, notify=globalChanged)
