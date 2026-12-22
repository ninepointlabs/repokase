"""GitHub Code browser & Commits API: branches, tags, contents, commits, commit diffs."""

from __future__ import annotations

import base64
from urllib.parse import quote

from .client import GitHubClient
from .errors import NotFound
from .pulls import normalize_file
from .rest import _repo_path

MAX_FILE_CHARS = 180_000


async def list_branches(client: GitHubClient, full_name: str, per_page: int = 100) -> list[str]:
    body = await client.rest("GET", f"{_repo_path(full_name)}/branches", params={"per_page": per_page})
    return [b["name"] for b in (body or []) if isinstance(b, dict) and b.get("name")]


async def list_tags(client: GitHubClient, full_name: str, per_page: int = 50) -> list[str]:
    body = await client.rest("GET", f"{_repo_path(full_name)}/tags", params={"per_page": per_page})
    return [t["name"] for t in (body or []) if isinstance(t, dict) and t.get("name")]


def _normalize_entry(e: dict) -> dict:
    return {
        "name": e.get("name") or "",
        "path": e.get("path") or "",
        "type": e.get("type") or "file",  # dir | file | symlink | submodule
        "size": int(e.get("size") or 0),
        "sha": e.get("sha") or "",
        "html_url": e.get("html_url") or "",
    }


async def list_directory(client: GitHubClient, full_name: str, path: str = "", ref: str = "") -> list[dict]:
    """List entries in a directory (dirs first, then files, case-insensitive)."""
    clean = path.strip("/")
    url = f"{_repo_path(full_name)}/contents" + (f"/{quote(clean, safe='/')}" if clean else "")
    params = {"ref": ref} if ref else None
    try:
        body = await client.rest("GET", url, params=params)
    except NotFound:
        return []
    if not isinstance(body, list):
        return []
    entries = [_normalize_entry(e) for e in body if isinstance(e, dict)]
    entries.sort(key=lambda e: (e["type"] != "dir", e["name"].lower()))
    return entries


async def fetch_file(client: GitHubClient, full_name: str, path: str, ref: str = "") -> dict:
    """Fetch and decode a file at `path` (supports text files; flags binary/oversized)."""
    clean = path.strip("/")
    url = f"{_repo_path(full_name)}/contents/{quote(clean, safe='/')}"
    params = {"ref": ref} if ref else None
    body = await client.rest("GET", url, params=params)
    if not isinstance(body, dict):
        return {"name": clean.rsplit("/", 1)[-1], "path": clean, "content": "", "is_binary": True, "size": 0, "html_url": ""}
    size = int(body.get("size") or 0)
    raw_content = body.get("content") or ""
    encoding = body.get("encoding") or ""
    is_binary = False
    text = ""
    if encoding == "base64" and raw_content:
        try:
            raw_bytes = base64.b64decode(raw_content)
        except ValueError:
            raw_bytes = b""
        if b"\x00" in raw_bytes[:4096]:
            is_binary = True
        else:
            text = raw_bytes.decode("utf-8", errors="replace")
    elif not raw_content and size > 0:
        # Files > 1MB return empty content in the GitHub contents API.
        is_binary = True
    truncated = False
    if len(text) > MAX_FILE_CHARS:
        text = text[:MAX_FILE_CHARS] + "\n\n… (file truncated for preview)"
        truncated = True
    line_count = text.count("\n") + (1 if text else 0)
    return {
        "name": body.get("name") or clean.rsplit("/", 1)[-1],
        "path": body.get("path") or clean,
        "size": size,
        "sha": body.get("sha") or "",
        "html_url": body.get("html_url") or "",
        "content": text,
        "is_binary": is_binary,
        "truncated": truncated,
        "lines": line_count,
    }


def normalize_commit(item: dict) -> dict:
    commit = item.get("commit") or {}
    author_meta = commit.get("author") or {}
    gh_author = item.get("author") or {}
    message = commit.get("message") or ""
    subject, _, rest = message.partition("\n")
    sha = item.get("sha") or ""
    stats = item.get("stats") or {}
    return {
        "sha": sha,
        "short_sha": sha[:7],
        "subject": subject.strip(),
        "body": rest.strip(),
        "author": gh_author.get("login") or author_meta.get("name") or "unknown",
        "date": author_meta.get("date") or "",
        "html_url": item.get("html_url") or "",
        "additions": int(stats.get("additions") or 0),
        "deletions": int(stats.get("deletions") or 0),
        "files": [normalize_file(f) for f in (item.get("files") or []) if isinstance(f, dict)],
    }


async def list_commits(client: GitHubClient, full_name: str, ref: str = "", per_page: int = 40) -> list[dict]:
    params: dict = {"per_page": per_page}
    if ref:
        params["sha"] = ref
    try:
        body = await client.rest("GET", f"{_repo_path(full_name)}/commits", params=params)
    except NotFound:
        return []
    return [normalize_commit(c) for c in (body or []) if isinstance(c, dict)]


async def get_commit(client: GitHubClient, full_name: str, sha: str) -> dict:
    body = await client.rest("GET", f"{_repo_path(full_name)}/commits/{quote(sha, safe='')}")
    return normalize_commit(body or {})
