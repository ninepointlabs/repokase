"""GitHub Notifications API: list unread/all, mark thread read, mark all read."""

from __future__ import annotations

import re

from .client import GitHubClient

_ITEM_NUM = re.compile(r"/(issues|pulls)/(\d+)$")


def _web_url(repo_full_name: str, subject_type: str, number: int) -> str:
    if not repo_full_name:
        return "https://github.com/notifications"
    if subject_type == "PullRequest" and number:
        return f"https://github.com/{repo_full_name}/pull/{number}"
    if subject_type == "Issue" and number:
        return f"https://github.com/{repo_full_name}/issues/{number}"
    return f"https://github.com/{repo_full_name}"


def normalize_notification(n: dict) -> dict:
    subj = n.get("subject") or {}
    repo = n.get("repository") or {}
    full_name = repo.get("full_name") or ""
    subj_type = subj.get("type") or ""
    subj_url = subj.get("url") or ""
    m = _ITEM_NUM.search(subj_url)
    number = int(m.group(2)) if m else 0
    return {
        "id": str(n.get("id") or ""),
        "unread": bool(n.get("unread")),
        "reason": n.get("reason") or "",
        "updated_at": n.get("updated_at") or "",
        "title": subj.get("title") or "",
        "type": subj_type,
        "repo_full_name": full_name,
        "number": number,
        "html_url": _web_url(full_name, subj_type, number),
    }


async def list_notifications(
    client: GitHubClient,
    *,
    all_items: bool = False,
    participating: bool = False,
    per_page: int = 50,
) -> list[dict]:
    body = await client.rest(
        "GET",
        "/notifications",
        params={
            "all": "true" if all_items else "false",
            "participating": "true" if participating else "false",
            "per_page": per_page,
        },
    )
    return [normalize_notification(n) for n in (body or []) if isinstance(n, dict)]


async def mark_thread_read(client: GitHubClient, thread_id: str) -> None:
    await client.rest("PATCH", f"/notifications/threads/{thread_id}")


async def mark_all_read(client: GitHubClient) -> None:
    await client.rest("PUT", "/notifications", json={"read": True})
