"""GitHub Releases REST endpoints: list, create, delete draft."""

from __future__ import annotations

from .client import GitHubClient
from .errors import NotFound
from .rest import _repo_path


def normalize_asset(a: dict) -> dict:
    return {
        "id": int(a.get("id") or 0),
        "name": a.get("name") or "",
        "size": int(a.get("size") or 0),
        "download_count": int(a.get("download_count") or 0),
        "download_url": a.get("browser_download_url") or "",
    }


def normalize_release(r: dict) -> dict:
    author = r.get("author") or {}
    return {
        "id": int(r.get("id") or 0),
        "tag_name": r.get("tag_name") or "",
        "name": r.get("name") or r.get("tag_name") or "Untitled release",
        "body": r.get("body") or "",
        "draft": bool(r.get("draft")),
        "prerelease": bool(r.get("prerelease")),
        "author": author.get("login") or "",
        "created_at": r.get("created_at") or "",
        "published_at": r.get("published_at") or r.get("created_at") or "",
        "html_url": r.get("html_url") or "",
        "assets": [normalize_asset(a) for a in (r.get("assets") or []) if isinstance(a, dict)],
    }


async def list_releases(client: GitHubClient, full_name: str, per_page: int = 30) -> list[dict]:
    try:
        body = await client.rest("GET", f"{_repo_path(full_name)}/releases", params={"per_page": per_page})
    except NotFound:
        return []
    return [normalize_release(r) for r in (body or []) if isinstance(r, dict)]


async def create_release(
    client: GitHubClient,
    full_name: str,
    tag_name: str,
    *,
    target_commitish: str = "",
    name: str = "",
    body: str = "",
    draft: bool = False,
    prerelease: bool = False,
    generate_notes: bool = False,
) -> dict:
    tag = (tag_name or "").strip()
    if not tag or " " in tag:
        raise ValueError("Tag name is required and cannot contain spaces (e.g. v1.2.0).")
    payload: dict = {
        "tag_name": tag,
        "name": (name or "").strip() or tag,
        "draft": bool(draft),
        "prerelease": bool(prerelease),
        "generate_release_notes": bool(generate_notes),
    }
    if target_commitish and target_commitish.strip():
        payload["target_commitish"] = target_commitish.strip()
    if body and body.strip():
        payload["body"] = body.strip()
    resp = await client.rest("POST", f"{_repo_path(full_name)}/releases", json=payload)
    return normalize_release(resp or {})


async def delete_release(client: GitHubClient, full_name: str, release_id: int) -> None:
    await client.rest("DELETE", f"{_repo_path(full_name)}/releases/{int(release_id)}")
