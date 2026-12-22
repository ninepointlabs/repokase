"""Phase 1 tests: README cache/fetch, create repo, attention summary, preferences, palette search."""

import asyncio
import base64
import json

import httpx
import pytest
import respx
from PySide6.QtCore import QCoreApplication

from repokase.api.client import API_URL
from repokase.api.health import compute_health
from repokase.auth.device_flow import TokenSet
from repokase.auth.token_store import MemoryTokenStore
from repokase.cache import db, store
from repokase.controllers.actions_controller import ActionsController
from repokase.controllers.auth_controller import AuthController
from repokase.controllers.detail_controller import DetailController
from repokase.controllers.repo_controller import AccountCache, RepoController

from test_cache import VIEWER, repo


@pytest.fixture(scope="module")
def qapp():
    return QCoreApplication.instance() or QCoreApplication([])


@pytest.fixture
async def env(qapp):
    conn = db.connect(":memory:")
    aid = store.save_account(conn, VIEWER)
    repos_seed = [
        repo("A", "alpha", viewer_permission="ADMIN", description="Alpha engine", pushed_at="2026-10-05T12:00:00Z", open_prs=3, open_issues=5),
        repo("B", "beta", owner="acme", full_name="acme/beta", owner_is_org=True, viewer_permission="WRITE", pushed_at="2026-10-04T12:00:00Z", open_prs=1, open_issues=2),
        repo("C", "gamma", viewer_permission="ADMIN", license_spdx="MIT", pushed_at="2026-10-06T12:00:00Z"),
    ]
    store.replace_repos(conn, aid, repos_seed)
    store.mark_sync(conn, aid, "repos")
    health = {
        "A": compute_health(repos_seed[0], {"alerts": 2, "ci": "SUCCESS", "stale_prs": 1, "has_readme": True}),
        "B": compute_health(repos_seed[1], {"alerts": 0, "ci": "FAILURE", "stale_prs": 0, "has_readme": True}),
        "C": compute_health(repos_seed[2], {"alerts": 0, "ci": "SUCCESS", "stale_prs": 0, "has_readme": True}),
    }
    store.save_health(conn, aid, health, {})
    http = httpx.AsyncClient()
    auth = AuthController(store=MemoryTokenStore(), http=http, accounts=AccountCache(conn))
    auth._token = TokenSet("gho_test", scope="read:org,read:user,repo,workflow")
    repos = RepoController(auth, conn)
    detail = DetailController(auth, repos)
    actions = ActionsController(auth, repos)
    auth._viewer = dict(VIEWER)
    auth._state = "signedIn"
    auth.signedIn.emit()
    yield auth, repos, detail, actions, conn
    detail._debounce.stop()
    for t in (detail._runs_task, detail._readme_task, detail._topics_task):
        if t:
            await asyncio.gather(t, return_exceptions=True)
    await actions.settle()
    await http.aclose()
    conn.close()


@respx.mock
async def test_readme_fetches_decodes_and_caches(env):
    _, _, detail, _, conn = env
    md = "# Alpha\n\nFast engine for things.\n"
    b64 = base64.b64encode(md.encode()).decode()
    respx.get(f"{API_URL}/repos/octo/alpha/readme").respond(
        json={"name": "README.md", "encoding": "base64", "content": b64, "html_url": "https://github.com/octo/alpha/blob/main/README.md"}
    )
    detail.select("A")
    detail.refreshReadme()
    if detail._readme_task:
        await asyncio.gather(detail._readme_task, return_exceptions=True)
    assert detail.property("readme") == md
    assert detail.property("readmeName") == "README.md"
    assert detail.property("readmeUrl").endswith("/README.md")
    assert store.load_readme(conn, 42, "A")["content"] == md


@respx.mock
async def test_readme_missing_404_clears_and_marks_synced(env):
    _, _, detail, _, conn = env
    respx.get(f"{API_URL}/repos/octo/gamma/readme").respond(404, json={"message": "Not Found"})
    detail.select("C")
    detail.refreshReadme()
    if detail._readme_task:
        await asyncio.gather(detail._readme_task, return_exceptions=True)
    assert detail.property("readme") == ""
    assert detail.property("readmeError") == ""
    assert detail.property("readmeSynced") != ""
    assert store.load_readme(conn, 42, "C") is None


@respx.mock
async def test_create_repo_personal_and_org(env):
    _, repos, _, actions, conn = env
    created_ids = []
    actions.created.connect(created_ids.append)

    personal = respx.post(f"{API_URL}/user/repos").respond(
        201,
        json={
            "node_id": "NEW1",
            "id": 9001,
            "name": "fresh-app",
            "full_name": "octo/fresh-app",
            "owner": {"login": "octo", "type": "User"},
            "description": "Brand new",
            "html_url": "https://github.com/octo/fresh-app",
            "visibility": "private",
            "private": True,
            "default_branch": "main",
            "license": {"spdx_id": "MIT"},
        },
    )
    actions.createRepo("fresh-app", "Brand new", "private", "octo", True, "mit")
    await actions.settle()
    assert personal.called
    body = json.loads(personal.calls.last.request.content)
    assert body == {"name": "fresh-app", "private": True, "auto_init": True, "description": "Brand new", "license_template": "mit"}
    assert created_ids == ["NEW1"]
    assert repos.source.get_repo("NEW1")["full_name"] == "octo/fresh-app"
    assert any(r["node_id"] == "NEW1" for r in store.load_repos(conn, 42))

    org_route = respx.post(f"{API_URL}/orgs/acme/repos").respond(
        201,
        json={
            "node_id": "NEW2",
            "id": 9002,
            "name": "org-tool",
            "full_name": "acme/org-tool",
            "owner": {"login": "acme", "type": "Organization"},
            "html_url": "https://github.com/acme/org-tool",
            "visibility": "public",
            "private": False,
        },
    )
    actions.createRepo("org-tool", "", "public", "acme", False, "")
    await actions.settle()
    assert org_route.called
    assert repos.source.get_repo("NEW2")["owner_is_org"] is True


async def test_create_repo_invalid_name_rejected_locally(env):
    _, _, _, actions, _ = env
    with respx.mock(assert_all_called=False) as mock:
        route = mock.post(f"{API_URL}/user/repos")
        actions.createRepo("bad name!", "", "private", "octo", True, "")
        await actions.settle()
        assert not route.called
    assert "Repository names" in actions.property("error")


def test_attention_stats_ordering_and_recent_repos(env):
    _, repos, _, _, _ = env
    items = repos.property("attentionItems")
    # Critical (security on A) sorts ahead of Serious (CI failure on B); C is healthy and excluded.
    assert [i["node_id"] for i in items] == ["A", "B"]
    assert items[0]["suggested_tab"] == "insights"
    assert items[1]["suggested_tab"] == "actions"
    stats = repos.property("attentionStats")
    assert stats == {"repos": 2, "security": 1, "ci": 1, "stalePrs": 1, "openPrs": 4, "openIssues": 7}
    recent = repos.property("recentRepos")
    assert [r["node_id"] for r in recent] == ["C", "A", "B"]


def test_preferences_persist_and_validate(env):
    auth, repos, _, _, conn = env
    assert repos.property("startupView") == "attention"
    assert repos.property("repoViewMode") == "workspace"
    repos.setProperty("startupView", "repos")
    repos.setProperty("repoViewMode", "split")
    repos.setProperty("startupView", "bogus")  # ignored
    assert store.get_setting(conn, "ui.preferences") == {"startupView": "repos", "repoViewMode": "split"}
    fresh = RepoController(auth, conn)
    assert fresh.property("startupView") == "repos"
    assert fresh.property("repoViewMode") == "split"


def test_global_repo_search_ignores_active_list_filters(env):
    _, repos, _, _, _ = env
    repos.property("list").setProperty("owner", "acme")
    assert repos.property("list").property("count") == 1
    results = repos.searchRepos("alpha", 10)
    assert [r["node_id"] for r in results] == ["A"]
