"""GitHub Explore: starred repositories, starring/unstarring, forking, and global repo search."""

from __future__ import annotations

from .actions import _repo_from_rest
from .client import GitHubClient
from .errors import NotFound
from .rest import _repo_path


def normalize_public_repo(item: dict) -> dict:
    owner = item.get("owner") or {}
    lic = (item.get("license") or {}).get("spdx_id")
    full_name = item.get("full_name") or ""
    return {
        "node_id": item.get("node_id") or "",
        "owner": owner.get("login") or full_name.partition("/")[0],
        "name": item.get("name") or full_name.partition("/")[2],
        "full_name": full_name,
        "description": item.get("description") or "",
        "url": item.get("html_url") or f"https://github.com/{full_name}",
        "clone_https": item.get("clone_url") or f"https://github.com/{full_name}.git",
        "clone_ssh": item.get("ssh_url") or f"git@github.com:{full_name}.git",
        "primary_language": item.get("language") or "",
        "stargazers": int(item.get("stargazers_count") or 0),
        "forks": int(item.get("forks_count") or 0),
        "open_issues": int(item.get("open_issues_count") or 0),
        "license_spdx": lic if lic and lic != "NOASSERTION" else "",
        "topics": list(item.get("topics") or []),
        "pushed_at": item.get("pushed_at") or "",
        "updated_at": item.get("updated_at") or "",
        "is_archived": bool(item.get("archived")),
    }


async def list_starred(client: GitHubClient, per_page: int = 50) -> list[dict]:
    body = await client.rest(
        "GET",
        "/user/starred",
        params={"per_page": per_page, "sort": "created", "direction": "desc"},
    )
    return [normalize_public_repo(r) for r in (body or []) if isinstance(r, dict)]


async def is_starred(client: GitHubClient, full_name: str) -> bool:
    try:
        await client.rest("GET", f"/user/starred/{full_name}")
        return True
    except NotFound:
        return False


async def set_starred(client: GitHubClient, full_name: str, starred: bool) -> None:
    method = "PUT" if starred else "DELETE"
    await client.rest(method, f"/user/starred/{full_name}")


async def search_repositories(
    client: GitHubClient,
    query: str,
    *,
    sort: str = "",
    per_page: int = 30,
) -> dict:
    q = (query or "").strip()
    if not q:
        return {"total_count": 0, "items": []}
    params: dict = {"q": q, "per_page": per_page}
    if sort in ("stars", "forks", "updated"):
        params["sort"] = sort
    body = await client.rest("GET", "/search/repositories", params=params) or {}
    return {
        "total_count": int(body.get("total_count") or 0),
        "items": [normalize_public_repo(r) for r in (body.get("items") or []) if isinstance(r, dict)],
    }


async def fork_repo(client: GitHubClient, full_name: str) -> dict:
    body = await client.rest("POST", f"{_repo_path(full_name)}/forks", json={}) or {}
    return _repo_from_rest(body)
