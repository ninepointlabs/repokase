"""Phase 3 tests: Code/Commits browser, Releases, Explore (Starred/Search/Fork), Local Git."""

import asyncio
import base64
import json
import subprocess

import httpx
import pytest
import respx
from PySide6.QtCore import QCoreApplication

from repokase import local_git
from repokase.api.client import API_URL
from repokase.auth.device_flow import TokenSet
from repokase.auth.token_store import MemoryTokenStore
from repokase.cache import db, store
from repokase.controllers.auth_controller import AuthController
from repokase.controllers.code_controller import CodeController
from repokase.controllers.detail_controller import DetailController
from repokase.controllers.explore_controller import ExploreController
from repokase.controllers.local_git_controller import LocalGitController
from repokase.controllers.releases_controller import ReleasesController
from repokase.controllers.repo_controller import AccountCache, RepoController

from test_cache import VIEWER, repo

REPO_BASE = f"{API_URL}/repos/octo/alpha"


@pytest.fixture(scope="module")
def qapp():
    return QCoreApplication.instance() or QCoreApplication([])


@pytest.fixture
async def env(qapp, tmp_path):
    conn = db.connect(":memory:")
    aid = store.save_account(conn, VIEWER)
    store.replace_repos(conn, aid, [
        repo("A", "alpha", viewer_permission="ADMIN", stargazers=10, default_branch="main"),
    ])
    store.mark_sync(conn, aid, "repos")
    http = httpx.AsyncClient()
    auth = AuthController(store=MemoryTokenStore(), http=http, accounts=AccountCache(conn))
    auth._token = TokenSet("gho_test", scope="notifications,read:org,read:user,repo,workflow")
    repos = RepoController(auth, conn)
    detail = DetailController(auth, repos)
    code = CodeController(auth, repos)
    releases = ReleasesController(auth, repos)
    explore = ExploreController(auth, repos, detail)
    lg = LocalGitController(repos, detail)
    lg.setProperty("projectsDir", str(tmp_path))
    auth._viewer = dict(VIEWER)
    auth._state = "signedIn"
    repos._load_cache(aid)
    yield auth, repos, detail, code, releases, explore, lg, conn, tmp_path
    detail._debounce.stop()
    await asyncio.gather(
        code.settle(), releases.settle(), explore.settle(), lg.settle(), return_exceptions=True
    )
    await http.aclose()
    conn.close()


# ----------------------------------------------------------- code & commits
@respx.mock
async def test_code_browser_dir_file_and_commits(env):
    _, _, _, code, _, _, _, _, _ = env
    respx.get(f"{REPO_BASE}/branches").respond(json=[{"name": "dev"}, {"name": "main"}])
    respx.get(f"{REPO_BASE}/tags").respond(json=[{"name": "v1.0.0"}])
    respx.get(f"{REPO_BASE}/contents").respond(json=[
        {"name": "README.md", "path": "README.md", "type": "file", "size": 120},
        {"name": "src", "path": "src", "type": "dir", "size": 0},
    ])
    code.loadRepo("A")
    await code.settle()
    assert code.property("branches") == ["main", "dev"]  # default branch first
    assert code.property("tags") == ["v1.0.0"]
    # Directories sort before files
    assert [e["name"] for e in code.property("entries")] == ["src", "README.md"]

    # Open file
    src_text = "fn main() {\n    println!(\"hi\");\n}\n"
    respx.get(f"{REPO_BASE}/contents/src/main.rs").respond(json={
        "name": "main.rs", "path": "src/main.rs", "size": len(src_text), "encoding": "base64",
        "content": base64.b64encode(src_text.encode()).decode(), "html_url": "https://github.com/octo/alpha/blob/main/src/main.rs",
    })
    code.openFile("src/main.rs")
    await code.settle()
    assert code.property("hasFile") is True
    assert code.property("file")["content"] == src_text
    assert code.property("file")["lines"] == 4
    code.goUp()
    assert code.property("hasFile") is False

    # Commits & commit diff
    respx.get(f"{REPO_BASE}/commits").respond(json=[
        {"sha": "1234567890abcdef", "commit": {"message": "feat: add CLI\n\nDetails here", "author": {"name": "Octo", "date": "2026-10-01T00:00:00Z"}},
         "author": {"login": "octo"}, "html_url": "https://github.com/octo/alpha/commit/1234567"},
    ])
    code.loadCommits()
    await code.settle()
    assert code.property("commits")[0]["short_sha"] == "1234567"
    assert code.property("commits")[0]["subject"] == "feat: add CLI"

    respx.get(f"{REPO_BASE}/commits/1234567890abcdef").respond(json={
        "sha": "1234567890abcdef", "commit": {"message": "feat: add CLI", "author": {"name": "Octo", "date": "2026-10-01T00:00:00Z"}},
        "stats": {"additions": 2, "deletions": 0},
        "files": [{"filename": "src/main.rs", "status": "added", "additions": 2, "deletions": 0, "changes": 2, "patch": "@@ -0,0 +1,2 @@\n+fn main() {}\n+"}],
    })
    code.openCommit("1234567890abcdef")
    await code.settle()
    assert code.property("hasCommit") is True
    assert code.property("selectedCommit")["files"][0]["lines"][1]["kind"] == "add"


# --------------------------------------------------------------- releases
@respx.mock
async def test_releases_list_create_and_delete(env):
    _, _, _, _, releases, _, _, _, _ = env
    respx.get(f"{REPO_BASE}/releases").respond(json=[
        {"id": 1, "tag_name": "v1.0.0", "name": "v1.0.0", "body": "Initial release", "draft": False, "prerelease": False,
         "author": {"login": "octo"}, "published_at": "2026-10-01T00:00:00Z", "html_url": "https://github.com/octo/alpha/releases/tag/v1.0.0",
         "assets": [{"id": 50, "name": "alpha.tar.gz", "size": 2048, "download_count": 42, "browser_download_url": "https://github.com/octo/alpha/releases/download/v1.0.0/alpha.tar.gz"}]},
    ])
    releases.loadRepo("A")
    await releases.settle()
    assert len(releases.property("items")) == 1
    assert releases.property("items")[0]["assets"][0]["name"] == "alpha.tar.gz"

    # Bad tag rejected locally
    releases.createRelease("A", "bad tag", "main", "", "", False, False, True)
    await releases.settle()
    assert "Tag name" in releases.property("error")

    # Create draft release
    create_route = respx.post(f"{REPO_BASE}/releases").respond(201, json={
        "id": 2, "tag_name": "v1.1.0", "name": "v1.1.0", "body": "Notes", "draft": True, "prerelease": False,
    })
    releases.createRelease("A", "v1.1.0", "main", "v1.1.0", "Notes", True, False, True)
    await releases.settle()
    sent = json.loads(create_route.calls.last.request.content)
    assert sent["tag_name"] == "v1.1.0" and sent["draft"] is True and sent["generate_release_notes"] is True
    assert [r["id"] for r in releases.property("items")] == [2, 1]

    # Delete draft
    del_route = respx.delete(f"{REPO_BASE}/releases/2").respond(204)
    releases.deleteRelease("A", 2)
    await releases.settle()
    assert del_route.called
    assert [r["id"] for r in releases.property("items")] == [1]


# ---------------------------------------------------------------- explore
@respx.mock
async def test_explore_starred_search_star_toggle_and_fork(env):
    _, repos, _, _, _, explore, _, conn, _ = env
    respx.get(f"{API_URL}/user/starred").respond(json=[
        {"node_id": "S1", "name": "cool", "full_name": "someone/cool", "owner": {"login": "someone"},
         "description": "Cool tool", "html_url": "https://github.com/someone/cool", "language": "Rust", "stargazers_count": 500},
    ])
    explore.loadStarred()
    await explore.settle()
    assert explore.isStarred("someone/cool") is True

    # Toggle star on our own repo A -> increments star count
    put_star = respx.put(f"{API_URL}/user/starred/octo/alpha").respond(204)
    explore.toggleStar("octo/alpha")
    await explore.settle()
    assert put_star.called
    assert explore.isStarred("octo/alpha") is True
    assert repos.source.get_repo("A")["stargazers"] == 11

    # Search GitHub
    respx.get(f"{API_URL}/search/repositories").respond(json={
        "total_count": 1,
        "items": [{"node_id": "X1", "name": "hypr", "full_name": "org/hypr", "owner": {"login": "org"}, "stargazers_count": 999}],
    })
    explore.search("hypr", "stars")
    await explore.settle()
    assert explore.property("searchTotal") == 1
    assert explore.property("searchItems")[0]["full_name"] == "org/hypr"

    # Fork adds to local repo cache + model and emits forked
    forked_ids = []
    explore.forked.connect(forked_ids.append)
    respx.post(f"{API_URL}/repos/org/hypr/forks").respond(202, json={
        "node_id": "FORK1", "id": 777, "name": "hypr", "full_name": "octo/hypr",
        "owner": {"login": "octo", "type": "User"}, "html_url": "https://github.com/octo/hypr", "fork": True,
    })
    explore.forkRepo("org/hypr")
    await explore.settle()
    assert forked_ids == ["FORK1"]
    assert repos.source.get_repo("FORK1")["is_fork"] is True
    assert any(r["node_id"] == "FORK1" for r in store.load_repos(conn, 42))


# -------------------------------------------------------------- local git
async def test_local_git_remote_parsing_scan_and_status(env):
    _, repos, detail, _, _, _, lg, conn, tmp_path = env
    assert local_git.parse_github_remote("git@github.com:Octo/Alpha.git") == "octo/alpha"
    assert local_git.parse_github_remote("https://github.com/octo/alpha.git") == "octo/alpha"
    assert local_git.parse_github_remote("https://gitlab.com/octo/alpha") == ""

    # Create a real tiny git repo inside tmp_path
    repo_dir = tmp_path / "alpha-local"
    repo_dir.mkdir()
    subprocess.run(["git", "init", "-b", "main"], cwd=repo_dir, check=True, capture_output=True)
    subprocess.run(["git", "remote", "add", "origin", "git@github.com:octo/alpha.git"], cwd=repo_dir, check=True, capture_output=True)

    lg.rescan()
    assert lg.localPathFor("octo/alpha") == str(repo_dir)
    detail.select("A")
    await lg.settle()
    st = lg.property("status")
    assert st["exists"] is True and st["branch"] == "main" and st["dirty"] is False

    # Add an untracked file -> dirty becomes True
    (repo_dir / "hello.txt").write_text("hi")
    lg.refreshStatus()
    await lg.settle()
    assert lg.property("status")["dirty"] is True

    # projectsDir persisted in SQLite
    assert store.get_setting(conn, "ui.localGit") == {"projectsDir": str(tmp_path)}
