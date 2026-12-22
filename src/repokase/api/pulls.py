"""GitHub Pull Requests: list, detail, diff files, checks, reviews, merge."""

from __future__ import annotations

from .client import GitHubClient
from .issues import normalize_label
from .rest import _repo_path

REVIEW_EVENTS = ("COMMENT", "APPROVE", "REQUEST_CHANGES")
MERGE_METHODS = ("merge", "squash", "rebase")
MAX_DIFF_LINES = 400


def normalize_pull(pr: dict) -> dict:
    user = pr.get("user") or {}
    head = pr.get("head") or {}
    base = pr.get("base") or {}
    merged = bool(pr.get("merged") or pr.get("merged_at"))
    state = "merged" if merged else (pr.get("state") or "open").lower()
    return {
        "number": int(pr.get("number") or 0),
        "title": pr.get("title") or "",
        "state": state,
        "draft": bool(pr.get("draft")),
        "merged": merged,
        "author": user.get("login") or "ghost",
        "avatar_url": user.get("avatar_url") or "",
        "body": pr.get("body") or "",
        "head_ref": head.get("ref") or "",
        "head_sha": head.get("sha") or "",
        "base_ref": base.get("ref") or "",
        "labels": [normalize_label(l) for l in (pr.get("labels") or []) if isinstance(l, dict)],
        "comments": int(pr.get("comments") or 0),
        "review_comments": int(pr.get("review_comments") or 0),
        "commits": int(pr.get("commits") or 0),
        "additions": int(pr.get("additions") or 0),
        "deletions": int(pr.get("deletions") or 0),
        "changed_files": int(pr.get("changed_files") or 0),
        "mergeable": pr.get("mergeable"),
        "mergeable_state": pr.get("mergeable_state") or "",
        "created_at": pr.get("created_at") or "",
        "updated_at": pr.get("updated_at") or "",
        "html_url": pr.get("html_url") or "",
    }


def parse_patch(patch: str) -> list[dict]:
    """Turn a unified diff patch into typed lines for fast themed rendering."""
    if not patch:
        return []
    lines = patch.splitlines()
    out: list[dict] = []
    for raw in lines[:MAX_DIFF_LINES]:
        if raw.startswith("@@"):
            kind = "hunk"
        elif raw.startswith("+"):
            kind = "add"
        elif raw.startswith("-"):
            kind = "del"
        else:
            kind = "ctx"
        out.append({"kind": kind, "text": raw})
    if len(lines) > MAX_DIFF_LINES:
        out.append({"kind": "hunk", "text": f"… {len(lines) - MAX_DIFF_LINES} more lines truncated"})
    return out


def normalize_file(f: dict) -> dict:
    patch = f.get("patch") or ""
    return {
        "filename": f.get("filename") or "",
        "status": f.get("status") or "modified",
        "additions": int(f.get("additions") or 0),
        "deletions": int(f.get("deletions") or 0),
        "changes": int(f.get("changes") or 0),
        "has_patch": bool(patch),
        "lines": parse_patch(patch),
    }


def normalize_review(r: dict) -> dict:
    user = r.get("user") or {}
    return {
        "id": r.get("id"),
        "author": user.get("login") or "ghost",
        "avatar_url": user.get("avatar_url") or "",
        "state": (r.get("state") or "").upper(),
        "body": r.get("body") or "",
        "created_at": r.get("submitted_at") or "",
        "html_url": r.get("html_url") or "",
        "kind": "review",
    }


def normalize_check(c: dict) -> dict:
    return {
        "id": c.get("id"),
        "name": c.get("name") or "Check",
        "status": c.get("status") or "",
        "conclusion": c.get("conclusion") or "",
        "html_url": c.get("html_url") or "",
    }


async def list_pulls(
    client: GitHubClient,
    full_name: str,
    *,
    state: str = "open",
    per_page: int = 50,
) -> list[dict]:
    body = await client.rest(
        "GET",
        f"{_repo_path(full_name)}/pulls",
        params={"state": state, "per_page": per_page, "sort": "updated", "direction": "desc"},
    )
    return [normalize_pull(p) for p in (body or []) if isinstance(p, dict)]


async def get_pull(client: GitHubClient, full_name: str, number: int) -> dict:
    body = await client.rest("GET", f"{_repo_path(full_name)}/pulls/{int(number)}")
    return normalize_pull(body or {})


async def list_pull_files(client: GitHubClient, full_name: str, number: int, per_page: int = 100) -> list[dict]:
    body = await client.rest(
        "GET", f"{_repo_path(full_name)}/pulls/{int(number)}/files", params={"per_page": per_page}
    )
    return [normalize_file(f) for f in (body or []) if isinstance(f, dict)]


async def list_pull_reviews(client: GitHubClient, full_name: str, number: int) -> list[dict]:
    body = await client.rest("GET", f"{_repo_path(full_name)}/pulls/{int(number)}/reviews", params={"per_page": 100})
    return [
        normalize_review(r)
        for r in (body or [])
        if isinstance(r, dict) and ((r.get("body") or "").strip() or r.get("state") in ("APPROVED", "CHANGES_REQUESTED"))
    ]


async def list_check_runs(client: GitHubClient, full_name: str, sha: str) -> list[dict]:
    if not sha:
        return []
    body = await client.rest("GET", f"{_repo_path(full_name)}/commits/{sha}/check-runs", params={"per_page": 50})
    return [normalize_check(c) for c in ((body or {}).get("check_runs") or []) if isinstance(c, dict)]


async def submit_review(
    client: GitHubClient,
    full_name: str,
    number: int,
    event: str,
    body: str = "",
) -> dict:
    event = (event or "").upper()
    if event not in REVIEW_EVENTS:
        raise ValueError(f"Unknown review event {event!r}")
    text = (body or "").strip()
    if event in ("COMMENT", "REQUEST_CHANGES") and not text:
        raise ValueError("Please enter review feedback before submitting.")
    payload: dict = {"event": event}
    if text:
        payload["body"] = text
    resp = await client.rest("POST", f"{_repo_path(full_name)}/pulls/{int(number)}/reviews", json=payload)
    return normalize_review(resp or {})


async def merge_pull(
    client: GitHubClient,
    full_name: str,
    number: int,
    *,
    method: str = "squash",
    commit_title: str = "",
) -> dict:
    method = (method or "squash").lower()
    if method not in MERGE_METHODS:
        raise ValueError(f"Unknown merge method {method!r}")
    payload: dict = {"merge_method": method}
    if commit_title and commit_title.strip():
        payload["commit_title"] = commit_title.strip()
    return await client.rest("PUT", f"{_repo_path(full_name)}/pulls/{int(number)}/merge", json=payload) or {}


async def set_pull_state(client: GitHubClient, full_name: str, number: int, state: str) -> dict:
    state = state.lower()
    if state not in ("open", "closed"):
        raise ValueError(f"Unknown pull request state {state!r}")
    resp = await client.rest("PATCH", f"{_repo_path(full_name)}/pulls/{int(number)}", json={"state": state})
    return normalize_pull(resp or {})
