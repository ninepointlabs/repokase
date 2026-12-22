"""GitHub Notifications inbox, exposed to QML as `Inbox`."""

from __future__ import annotations

import asyncio
import logging

from PySide6.QtCore import Property, QObject, Signal, Slot

from ..api import notifications as api
from ..api.errors import ApiError, AuthExpired, ScopeMissing
from .auth_controller import AuthController
from .detail_controller import explain

log = logging.getLogger(__name__)


class InboxController(QObject):
    changed = Signal()
    done = Signal(str)

    def __init__(self, auth: AuthController, parent=None):
        super().__init__(parent)
        self._auth = auth
        self._items: list[dict] = []
        self._show_all = False
        self._participating = False
        self._loading = False
        self._loaded = False
        self._busy = False
        self._error = ""
        self._task: asyncio.Task | None = None
        self._action_task: asyncio.Task | None = None

        auth.signedIn.connect(self._on_signed_in)
        auth.reauthorized.connect(self._on_signed_in)
        auth.signedOut.connect(self._reset)

    def _on_signed_in(self) -> None:
        if not self._auth.property("needsNotificationsScope"):
            self.refresh()

    def _reset(self) -> None:
        for t in (self._task, self._action_task):
            if t and not t.done():
                t.cancel()
        self._items = []
        self._loading = False
        self._loaded = False
        self._busy = False
        self._error = ""
        self.changed.emit()

    @Slot()
    def refresh(self) -> None:
        if self._auth.account_id is None or self._auth.property("needsNotificationsScope"):
            return
        if self._task and not self._task.done():
            self._task.cancel()
        self._task = asyncio.ensure_future(self._fetch())

    async def _fetch(self) -> None:
        self._loading = True
        self._error = ""
        self.changed.emit()
        try:
            items = await api.list_notifications(
                self._auth.api, all_items=self._show_all, participating=self._participating
            )
        except asyncio.CancelledError:
            raise
        except AuthExpired:
            self._loading = False
            self.changed.emit()
            await self._auth.expire_session()
            return
        except ScopeMissing:
            self._loading = False
            self._error = ""
            self.changed.emit()
            return
        except Exception as exc:  # noqa: BLE001
            self._loading = False
            self._error = explain(exc, "load notifications", "notifications")
            self.changed.emit()
            if not isinstance(exc, ApiError):
                log.exception("Notifications fetch failed")
            return
        self._items = items
        self._loading = False
        self._loaded = True
        self.changed.emit()

    @Slot(bool)
    def setShowAll(self, on: bool) -> None:
        if on == self._show_all:
            return
        self._show_all = on
        self.changed.emit()
        self.refresh()

    @Slot(bool)
    def setParticipating(self, on: bool) -> None:
        if on == self._participating:
            return
        self._participating = on
        self.changed.emit()
        self.refresh()

    @Slot(str)
    def markRead(self, thread_id: str) -> None:
        if not thread_id or self._busy:
            return

        async def go():
            self._busy = True
            self._error = ""
            self.changed.emit()
            try:
                await api.mark_thread_read(self._auth.api, thread_id)
            except AuthExpired:
                self._busy = False
                self.changed.emit()
                await self._auth.expire_session()
                return
            except ApiError as exc:
                self._busy = False
                self._error = explain(exc, "mark notification read", "notifications")
                self.changed.emit()
                return
            self._busy = False
            if self._show_all:
                self._items = [
                    dict(n, unread=False) if n["id"] == thread_id else n for n in self._items
                ]
            else:
                self._items = [n for n in self._items if n["id"] != thread_id]
            self.changed.emit()

        self._action_task = asyncio.ensure_future(go())

    @Slot()
    def markAllRead(self) -> None:
        if self._busy:
            return

        async def go():
            self._busy = True
            self._error = ""
            self.changed.emit()
            try:
                await api.mark_all_read(self._auth.api)
            except AuthExpired:
                self._busy = False
                self.changed.emit()
                await self._auth.expire_session()
                return
            except ApiError as exc:
                self._busy = False
                self._error = explain(exc, "mark all notifications read", "notifications")
                self.changed.emit()
                return
            self._busy = False
            if self._show_all:
                self._items = [dict(n, unread=False) for n in self._items]
            else:
                self._items = []
            self.changed.emit()
            self.done.emit("All notifications marked as read")

        self._action_task = asyncio.ensure_future(go())

    async def settle(self) -> None:
        for t in (self._task, self._action_task):
            if t:
                await asyncio.gather(t, return_exceptions=True)

    items = Property("QVariantList", lambda self: self._items, notify=changed)
    unreadCount = Property(int, lambda self: sum(1 for n in self._items if n.get("unread")), notify=changed)
    showAll = Property(bool, lambda self: self._show_all, notify=changed)
    participating = Property(bool, lambda self: self._participating, notify=changed)
    loading = Property(bool, lambda self: self._loading, notify=changed)
    loaded = Property(bool, lambda self: self._loaded, notify=changed)
    busy = Property(bool, lambda self: self._busy, notify=changed)
    error = Property(str, lambda self: self._error, notify=changed)
