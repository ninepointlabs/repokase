"""GitHub Issues REST endpoints + cross-repo issue/PR search."""

from __future__ import annotations

import re

from .client import GitHubClient
from .rest import _repo_path

_REPO_FROM_API = re.compile(r"/repos/([^/]+/[^/]+)$")


def normalize_label(label: dict) -> dict:
    return {
        "name": label.get("name") or "",
        "color": "#" + (label.get("color") or "888888").lstrip("#"),
        "description": label.get("description") or "",
    }


def normalize_comment(c: dict) -> dict:
    user = c.get("user") or {}
    return {
        "id": c.get("id"),
        "author": user.get("login") or "ghost",
        "avatar_url": user.get("avatar_url") or "",
        "body": c.get("body") or "",
        "created_at": c.get("created_at") or "",
        "updated_at": c.get("updated_at") or "",
        "html_url": c.get("html_url") or "",
        "kind": "comment",
    }


def normalize_issue(item: dict) -> dict:
    user = item.get("user") or {}
    repo_url = item.get("repository_url") or ""
    m = _REPO_FROM_API.search(repo_url)
    repo_full_name = m.group(1) if m else ""
    return {
        "number": int(item.get("number") or 0),
        "title": item.get("title") or "",
        "state": (item.get("state") or "open").lower(),
        "state_reason": item.get("state_reason") or "",
        "author": user.get("login") or "ghost",
        "avatar_url": user.get("avatar_url") or "",
        "body": item.get("body") or "",
        "labels": [normalize_label(l) for l in (item.get("labels") or []) if isinstance(l, dict)],
        "assignees": [a.get("login") for a in (item.get("assignees") or []) if isinstance(a, dict) and a.get("login")],
        "comments": int(item.get("comments") or 0),
        "created_at": item.get("created_at") or "",
        "updated_at": item.get("updated_at") or "",
        "html_url": item.get("html_url") or "",
        "is_pr": "pull_request" in item,
        "draft": bool(item.get("draft")),
        "repo_full_name": repo_full_name,
    }


async def list_issues(
    client: GitHubClient,
    full_name: str,
    *,
    state: str = "open",
    per_page: int = 50,
) -> list[dict]:
    body = await client.rest(
        "GET",
        f"{_repo_path(full_name)}/issues",
        params={"state": state, "per_page": per_page, "sort": "updated", "direction": "desc"},
    )
    return [normalize_issue(i) for i in (body or []) if isinstance(i, dict) and "pull_request" not in i]


async def get_issue(client: GitHubClient, full_name: str, number: int) -> dict:
    body = await client.rest("GET", f"{_repo_path(full_name)}/issues/{int(number)}")
    return normalize_issue(body or {})


async def list_issue_comments(
    client: GitHubClient,
    full_name: str,
    number: int,
    *,
    per_page: int = 100,
) -> list[dict]:
    body = await client.rest(
        "GET",
        f"{_repo_path(full_name)}/issues/{int(number)}/comments",
        params={"per_page": per_page},
    )
    return [normalize_comment(c) for c in (body or []) if isinstance(c, dict)]


async def list_labels(client: GitHubClient, full_name: str, per_page: int = 100) -> list[dict]:
    body = await client.rest("GET", f"{_repo_path(full_name)}/labels", params={"per_page": per_page})
    return [normalize_label(l) for l in (body or []) if isinstance(l, dict)]


async def create_issue(
    client: GitHubClient,
    full_name: str,
    title: str,
    *,
    body: str = "",
    labels: list[str] | None = None,
) -> dict:
    title = (title or "").strip()
    if not title:
        raise ValueError("Issue title cannot be empty.")
    payload: dict = {"title": title}
    if body and body.strip():
        payload["body"] = body.strip()
    if labels:
        payload["labels"] = [str(l) for l in labels if str(l).strip()]
    resp = await client.rest("POST", f"{_repo_path(full_name)}/issues", json=payload)
    return normalize_issue(resp or {})


async def add_comment(client: GitHubClient, full_name: str, number: int, body: str) -> dict:
    text = (body or "").strip()
    if not text:
        raise ValueError("Comment cannot be empty.")
    resp = await client.rest("POST", f"{_repo_path(full_name)}/issues/{int(number)}/comments", json={"body": text})
    return normalize_comment(resp or {})


async def set_issue_state(client: GitHubClient, full_name: str, number: int, state: str) -> dict:
    state = state.lower()
    if state not in ("open", "closed"):
        raise ValueError(f"Unknown issue state {state!r}")
    resp = await client.rest("PATCH", f"{_repo_path(full_name)}/issues/{int(number)}", json={"state": state})
    return normalize_issue(resp or {})


async def search_user_items(
    client: GitHubClient,
    login: str,
    *,
    is_pr: bool = False,
    filter_kind: str = "involved",
    state: str = "open",
    per_page: int = 40,
) -> list[dict]:
    """Cross-repo issues or PRs via GitHub's search API."""
    if not login:
        return []
    kind_tok = "is:pr" if is_pr else "is:issue"
    state_tok = f"is:{state}" if state in ("open", "closed") else ""
    who_tok = {
        "assigned": f"assignee:{login}",
        "created": f"author:{login}",
        "review": f"review-requested:{login}",
        "mentioned": f"mentions:{login}",
        "involved": f"involves:{login}",
    }.get(filter_kind, f"involves:{login}")
    q = " ".join(p for p in (kind_tok, state_tok, who_tok, "archived:false") if p)
    body = await client.rest(
        "GET",
        "/search/issues",
        params={"q": q, "sort": "updated", "order": "desc", "per_page": per_page},
    )
    return [normalize_issue(i) for i in ((body or {}).get("items") or []) if isinstance(i, dict)]
