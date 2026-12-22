"""Phase 2 tests: Issues, Pull Requests (+ diffs/reviews/merge), Actions job logs, Notifications Inbox."""

import asyncio
import json

import httpx
import pytest
import respx
from PySide6.QtCore import QCoreApplication

from repokase.api.client import API_URL
from repokase.auth.device_flow import TokenSet
from repokase.auth.token_store import MemoryTokenStore
from repokase.cache import db, store
from repokase.controllers.auth_controller import AuthController
from repokase.controllers.detail_controller import DetailController
from repokase.controllers.inbox_controller import InboxController
from repokase.controllers.issues_controller import IssuesController
from repokase.controllers.pulls_controller import PullsController
from repokase.controllers.repo_controller import AccountCache, RepoController
from repokase.controllers.workflows_controller import WorkflowsController

from test_cache import VIEWER, repo

REPO_BASE = f"{API_URL}/repos/octo/alpha"


@pytest.fixture(scope="module")
def qapp():
    return QCoreApplication.instance() or QCoreApplication([])


@pytest.fixture
async def env(qapp):
    conn = db.connect(":memory:")
    aid = store.save_account(conn, VIEWER)
    store.replace_repos(conn, aid, [
        repo("A", "alpha", viewer_permission="ADMIN", open_issues=3, open_prs=2),
    ])
    store.mark_sync(conn, aid, "repos")
    http = httpx.AsyncClient()
    auth = AuthController(store=MemoryTokenStore(), http=http, accounts=AccountCache(conn))
    auth._token = TokenSet("gho_test", scope="notifications,read:org,read:user,repo,workflow")
    repos = RepoController(auth, conn)
    detail = DetailController(auth, repos)
    workflows = WorkflowsController(auth, repos, detail)
    issues = IssuesController(auth, repos)
    pulls = PullsController(auth, repos)
    inbox = InboxController(auth)
    auth._viewer = dict(VIEWER)
    auth._state = "signedIn"
    # Don't fire signedIn before respx routes are set up unless we control it; load repo cache directly.
    repos._load_cache(aid)
    yield auth, repos, detail, workflows, issues, pulls, inbox
    detail._debounce.stop()
    workflows._reload.stop()
    await asyncio.gather(
        workflows.settle(), issues.settle(), pulls.settle(), inbox.settle(), return_exceptions=True
    )
    await http.aclose()
    conn.close()


# ------------------------------------------------------------------ issues
@respx.mock
async def test_issues_list_detail_create_comment_close(env):
    _, repos, _, _, issues, _, _ = env
    respx.get(f"{REPO_BASE}/issues").respond(json=[
        {"number": 10, "title": "Fix crash", "state": "open", "user": {"login": "alice"}, "labels": [{"name": "bug", "color": "ff0000"}], "comments": 1, "created_at": "2026-10-01T00:00:00Z", "updated_at": "2026-10-02T00:00:00Z", "html_url": "https://github.com/octo/alpha/issues/10"},
        {"number": 11, "title": "A PR masquerading", "state": "open", "pull_request": {}, "user": {"login": "bob"}},
    ])
    respx.get(f"{REPO_BASE}/labels").respond(json=[{"name": "bug", "color": "ff0000"}])

    issues.loadRepo("A", "open")
    await issues.settle()
    # PRs are filtered out of the issues list.
    assert [i["number"] for i in issues.property("items")] == [10]
    assert issues.property("labels")[0]["name"] == "bug"

    # Open issue + comments
    respx.get(f"{REPO_BASE}/issues/10").respond(json={
        "number": 10, "title": "Fix crash", "state": "open", "body": "Stack trace here",
        "user": {"login": "alice"}, "comments": 1, "created_at": "2026-10-01T00:00:00Z", "updated_at": "2026-10-02T00:00:00Z",
    })
    respx.get(f"{REPO_BASE}/issues/10/comments").respond(json=[
        {"id": 1, "user": {"login": "octo"}, "body": "Looking into it", "created_at": "2026-10-02T01:00:00Z"},
    ])
    issues.openIssue("A", 10)
    await issues.settle()
    assert issues.property("current")["body"] == "Stack trace here"
    assert len(issues.property("comments")) == 1

    # Post comment
    comment_route = respx.post(f"{REPO_BASE}/issues/10/comments").respond(
        201, json={"id": 2, "user": {"login": "octo"}, "body": "Fixed in main", "created_at": "2026-10-03T00:00:00Z"}
    )
    issues.addComment("Fixed in main")
    await issues.settle()
    assert comment_route.called
    assert len(issues.property("comments")) == 2

    # Close issue -> removes from open list and decrements repo open_issues
    respx.patch(f"{REPO_BASE}/issues/10").respond(json={"number": 10, "title": "Fix crash", "state": "closed", "user": {"login": "alice"}})
    issues.setState("closed")
    await issues.settle()
    assert issues.property("current")["state"] == "closed"
    assert issues.property("items") == []
    assert repos.source.get_repo("A")["open_issues"] == 2

    # Create issue -> prepends & increments repo open_issues
    create_route = respx.post(f"{REPO_BASE}/issues").respond(
        201, json={"number": 12, "title": "Add dark mode", "state": "open", "body": "Please", "user": {"login": "octo"}}
    )
    issues.createIssue("A", "Add dark mode", "Please", ["bug"])
    await issues.settle()
    assert json.loads(create_route.calls.last.request.content) == {"title": "Add dark mode", "body": "Please", "labels": ["bug"]}
    assert issues.property("selectedNumber") == 12
    assert repos.source.get_repo("A")["open_issues"] == 3


@respx.mock
async def test_global_issues_search_and_node_lookup(env):
    _, repos, _, _, issues, _, _ = env
    respx.get(f"{API_URL}/search/issues").respond(json={"items": [
        {"number": 7, "title": "Global bug", "state": "open", "user": {"login": "octo"},
         "repository_url": f"{API_URL}/repos/octo/alpha", "html_url": "https://github.com/octo/alpha/issues/7"},
    ]})
    issues.loadGlobal("assigned", "open")
    await issues.settle()
    got = issues.property("globalItems")
    assert len(got) == 1 and got[0]["repo_full_name"] == "octo/alpha"
    assert repos.nodeIdFor("octo/alpha") == "A"
    assert repos.nodeIdFor("OCTO/ALPHA") == "A"


# ------------------------------------------------------------------- pulls
@respx.mock
async def test_pulls_detail_diff_checks_review_and_merge(env):
    _, repos, _, _, _, pulls, _ = env
    respx.get(f"{REPO_BASE}/pulls").respond(json=[
        {"number": 4, "title": "Refactor parser", "state": "open", "draft": False,
         "user": {"login": "alice"}, "head": {"ref": "feat/parser", "sha": "abc123"}, "base": {"ref": "main"}},
    ])
    pulls.loadRepo("A", "open")
    await pulls.settle()
    assert [p["number"] for p in pulls.property("items")] == [4]

    respx.get(f"{REPO_BASE}/pulls/4").respond(json={
        "number": 4, "title": "Refactor parser", "state": "open", "draft": False, "merged": False,
        "user": {"login": "alice"}, "body": "Cleans up lexer",
        "head": {"ref": "feat/parser", "sha": "abc123"}, "base": {"ref": "main"},
        "commits": 2, "additions": 15, "deletions": 3, "changed_files": 1, "mergeable": True,
    })
    respx.get(f"{REPO_BASE}/issues/4/comments").respond(json=[
        {"id": 100, "user": {"login": "bob"}, "body": "Looks tidy", "created_at": "2026-10-02T10:00:00Z"},
    ])
    respx.get(f"{REPO_BASE}/pulls/4/reviews").respond(json=[
        {"id": 200, "user": {"login": "carol"}, "state": "APPROVED", "body": "LGTM", "submitted_at": "2026-10-02T11:00:00Z"},
    ])
    respx.get(f"{REPO_BASE}/pulls/4/files").respond(json=[
        {"filename": "src/parser.py", "status": "modified", "additions": 2, "deletions": 1, "changes": 3,
         "patch": "@@ -1,3 +1,4 @@\n context\n-old\n+new\n+added"},
    ])
    respx.get(f"{REPO_BASE}/commits/abc123/check-runs").respond(json={"check_runs": [
        {"id": 1, "name": "pytest", "status": "completed", "conclusion": "success"},
    ]})

    pulls.openPull("A", 4)
    await pulls.settle()
    assert pulls.property("current")["additions"] == 15
    assert [t["kind"] for t in pulls.property("timeline")] == ["comment", "review"]
    lines = pulls.property("files")[0]["lines"]
    assert [l["kind"] for l in lines] == ["hunk", "ctx", "del", "add", "add"]
    assert pulls.property("checks")[0]["conclusion"] == "success"

    # Request changes with empty body rejected locally
    pulls.submitReview("REQUEST_CHANGES", "   ")
    await pulls.settle()
    assert "feedback" in pulls.property("detailError")

    # Approve works even without body
    rev_route = respx.post(f"{REPO_BASE}/pulls/4/reviews").respond(
        200, json={"id": 201, "user": {"login": "octo"}, "state": "APPROVED", "body": "", "submitted_at": "2026-10-02T12:00:00Z"}
    )
    pulls.submitReview("APPROVE", "")
    await pulls.settle()
    assert rev_route.called
    assert len(pulls.property("timeline")) == 3

    # Merge PR -> marks merged and decrements repo open_prs
    merge_route = respx.put(f"{REPO_BASE}/pulls/4/merge").respond(200, json={"merged": True})
    pulls.mergePull("squash", "")
    await pulls.settle()
    assert json.loads(merge_route.calls.last.request.content) == {"merge_method": "squash"}
    assert pulls.property("current")["state"] == "merged"
    assert repos.source.get_repo("A")["open_prs"] == 1


# ------------------------------------------------------- actions job logs
@respx.mock
async def test_workflow_inspector_loads_jobs_and_follows_log_redirect_without_auth(env):
    _, _, _, workflows, _, _, _ = env
    respx.get(f"{REPO_BASE}/actions/runs/55/jobs").respond(json={"jobs": [
        {"id": 101, "name": "lint", "status": "completed", "conclusion": "success", "steps": [{"number": 1, "name": "ruff", "status": "completed", "conclusion": "success"}]},
        {"id": 102, "name": "test", "status": "completed", "conclusion": "failure", "steps": [{"number": 1, "name": "pytest", "status": "completed", "conclusion": "failure"}]},
    ]})
    respx.get(f"{REPO_BASE}/actions/jobs/102/logs").respond(
        302, headers={"Location": "https://pipelines.actions.githubusercontent.com/signed-log"}
    )
    log_route = respx.get("https://pipelines.actions.githubusercontent.com/signed-log").respond(
        200, text="\x1b[31mFAILED test_foo\x1b[0m\nAssertionError\n"
    )

    workflows.inspectRun("A", {"id": 55, "name": "CI", "conclusion": "failure", "run_number": 9})
    await workflows.settle()
    # Auto-selected the failed job (#102)
    assert workflows.property("inspecting") is True
    assert workflows.property("selectedJobId") == 102
    assert workflows.property("jobLog") == "FAILED test_foo\nAssertionError\n"
    # Critical: Authorization header must NOT be sent to the signed Azure blob URL
    assert "authorization" not in {k.lower() for k in log_route.calls.last.request.headers}

    workflows.closeInspector()
    assert workflows.property("inspecting") is False
    assert workflows.property("jobs") == []


# ----------------------------------------------------------- notifications
@respx.mock
async def test_inbox_list_mark_read_and_scope_check(env):
    auth, _, _, _, _, _, inbox = env
    assert auth.property("needsNotificationsScope") is False

    respx.get(f"{API_URL}/notifications").respond(json=[
        {
            "id": "901", "unread": True, "reason": "review_requested", "updated_at": "2026-10-05T10:00:00Z",
            "subject": {"title": "Refactor parser", "type": "PullRequest", "url": f"{REPO_BASE}/pulls/4"},
            "repository": {"full_name": "octo/alpha"},
        },
        {
            "id": "902", "unread": True, "reason": "mention", "updated_at": "2026-10-05T09:00:00Z",
            "subject": {"title": "Fix crash", "type": "Issue", "url": f"{REPO_BASE}/issues/10"},
            "repository": {"full_name": "octo/alpha"},
        },
    ])
    inbox.refresh()
    await inbox.settle()
    assert inbox.property("unreadCount") == 2
    assert inbox.property("items")[0]["number"] == 4
    assert inbox.property("items")[1]["number"] == 10

    patch_route = respx.patch(f"{API_URL}/notifications/threads/901").respond(205)
    inbox.markRead("901")
    await inbox.settle()
    assert patch_route.called
    assert inbox.property("unreadCount") == 1

    put_route = respx.put(f"{API_URL}/notifications").respond(205)
    inbox.markAllRead()
    await inbox.settle()
    assert put_route.called
    assert inbox.property("unreadCount") == 0

    # Token without notifications scope triggers needsNotificationsScope
    auth._token = TokenSet("gho_old", scope="read:org,read:user,repo,workflow")
    auth.api.granted_scopes = None
    assert auth.property("needsNotificationsScope") is True
