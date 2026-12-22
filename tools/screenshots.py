#!/usr/bin/env python3
"""Regenerate the README screenshots from invented demo data.

    .venv/bin/python tools/screenshots.py            # all scenes -> docs/screenshots/
    .venv/bin/python tools/screenshots.py hero       # one scene

Nothing here touches the network, the keyring or your real cache: every
scene runs in its own offscreen process against a throwaway database, with
an HTTP client whose transport refuses all requests.
"""

from __future__ import annotations

import asyncio
import json
import os
import random
import shutil
import subprocess
import sys
import tempfile
import time
from datetime import UTC, date, datetime, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "docs" / "screenshots"
THEMES = Path(os.environ.get("OMARCHY_THEMES", "/usr/share/omarchy/themes"))

# name: (theme, width, height)
SCENES = {
    "hero": ("ristretto", 1600, 900),
    "repos": ("ristretto", 1600, 900),
    "workspace": ("ristretto", 1600, 900),
    "code": ("ristretto", 1600, 900),
    "issues": ("ristretto", 1600, 900),
    "pr-diff": ("ristretto", 1600, 900),
    "actions-logs": ("ristretto", 1600, 900),
    "releases": ("ristretto", 1600, 900),
    "inbox": ("ristretto", 1600, 900),
    "explore": ("ristretto", 1600, 900),
    "theme-tokyo-night": ("tokyo-night", 1600, 900),
    "theme-latte": ("catppuccin-latte", 1600, 900),
    "details-traffic": ("ristretto", 1600, 900),
    "run-workflow": ("ristretto", 1600, 900),
    "bulk": ("ristretto", 1600, 900),
    "narrow": ("ristretto", 760, 900),
    "sign-in": ("ristretto", 960, 640),
}

NOW = time.time()
DAY = 86400


def iso(days_ago: float) -> str:
    return datetime.fromtimestamp(NOW - days_ago * DAY, UTC).strftime("%Y-%m-%dT%H:%M:%SZ")


# ----------------------------------------------------------------- demo data
VIEWER = {"databaseId": 1001, "login": "mira-codes", "name": "Mira Lindqvist", "avatarUrl": "", "url": "https://github.com/mira-codes"}

# (name, owner, description, visibility, language, stars, forks, watchers, issues, prs,
#  pushed days ago, topics, license, extra)
REPOS = [
    ("hyprglow", "mira-codes", "Animated window borders and glow effects for Hyprland", "PUBLIC", "Rust", 1284, 61, 23, 14, 3, 0.1, ["hyprland", "wayland", "rust"], "MIT", {}),
    ("omarchy-weather", "mira-codes", "Weather chip and forecast panel for the Omarchy bar", "PUBLIC", "QML", 342, 18, 9, 4, 1, 0.8, ["omarchy", "qml", "weather"], "MIT", {}),
    ("dotfiles", "mira-codes", "My Arch + Hyprland setup, managed with chezmoi", "PUBLIC", "Shell", 97, 12, 4, 0, 0, 1.5, ["dotfiles", "arch-linux"], "MIT", {}),
    ("tinygrep", "mira-codes", "A tiny, fast grep with gitignore support", "PUBLIC", "Go", 611, 29, 14, 7, 2, 2.2, ["cli", "search", "go"], "Apache-2.0", {}),
    ("notes-sync", "mira-codes", "Encrypted markdown notes synced over Syncthing", "PRIVATE", "Python", 0, 0, 1, 2, 0, 3.0, ["notes", "encryption"], None, {}),
    ("pixel-forge", "mira-codes", "Pixel-art editor with onion skinning and palettes", "PUBLIC", "C++", 2210, 143, 57, 38, 9, 3.4, ["pixel-art", "editor", "qt"], "GPL-3.0", {}),
    ("portfolio", "mira-codes", "Personal site: projects, writing and talks", "PUBLIC", "TypeScript", 18, 3, 2, 0, 1, 5.0, ["astro", "website"], "MIT", {}),
    ("omarchy-pomodoro", "mira-codes", "Focus timer widget with session stats", "PUBLIC", "QML", 156, 7, 5, 3, 0, 6.0, ["omarchy", "productivity"], "MIT", {}),
    ("habit-loop", "mira-codes", "Android habit tracker with streaks and widgets", "PUBLIC", "Kotlin", 74, 6, 3, 5, 2, 9.0, ["android", "habits"], "MIT", {}),
    ("infra", "studio-north", "Terraform and Ansible for the studio's servers", "PRIVATE", "HCL", 0, 0, 3, 6, 4, 1.1, ["terraform", "ansible"], None, {"viewer_permission": "WRITE"}),
    ("design-tokens", "studio-north", "Shared color, type and spacing tokens", "INTERNAL", "JavaScript", 0, 0, 8, 1, 2, 4.2, ["design-system"], None, {"viewer_permission": "MAINTAIN"}),
    ("shader-lab", "mira-codes", "GLSL experiments and a live-reload playground", "PUBLIC", "GLSL", 431, 22, 11, 0, 0, 14.0, ["glsl", "graphics"], None, {}),
    ("wayland-screencap", "mira-codes", "Screen recording helper built on wf-recorder", "PUBLIC", "Rust", 205, 9, 6, 2, 1, 20.0, ["wayland", "recording"], "MIT", {}),
    ("rss-digest", "mira-codes", "Morning RSS digest emailed as a single page", "PUBLIC", "Python", 38, 2, 2, 1, 0, 34.0, ["rss", "email"], "MIT", {}),
    ("neovim-config", "mira-codes", "", "PUBLIC", "Lua", 52, 8, 2, 0, 0, 41.0, ["neovim"], "MIT", {"is_fork": True}),
    ("kbd-layouts", "mira-codes", "Custom keyboard layouts for Colemak-DH", "PUBLIC", "C", 19, 1, 1, 0, 0, 70.0, ["keyboard"], "MIT", {}),
    ("ci-templates", "studio-north", "Reusable GitHub Actions workflows", "PUBLIC", "YAML", 64, 11, 9, 2, 3, 12.0, ["github-actions", "ci"], "MIT", {"viewer_permission": "ADMIN"}),
    ("hackathon-2024", "mira-codes", "Weekend project: plant watering bot", "PUBLIC", "Python", 11, 0, 1, 0, 0, 380.0, ["iot"], None, {}),
    ("old-blog", "mira-codes", "Jekyll blog, replaced by portfolio", "PUBLIC", "HTML", 5, 1, 1, 0, 0, 900.0, ["jekyll"], "MIT", {"is_archived": True}),
    ("advent-of-code", "mira-codes", "Solutions in a different language each year", "PUBLIC", "Zig", 88, 4, 3, 0, 0, 280.0, ["advent-of-code"], "MIT", {}),
]

# node_id -> health signals the scenes should show
SIGNALS = {
    "pixel-forge": {"alerts": 2, "ci": "SUCCESS", "stale_prs": 3, "has_readme": True},
    "tinygrep": {"alerts": 0, "ci": "FAILURE", "stale_prs": 0, "has_readme": True},
    "infra": {"alerts": 0, "ci": "FAILURE", "stale_prs": 1, "has_readme": True},
    "shader-lab": {"alerts": 0, "ci": None, "stale_prs": 0, "has_readme": False},
    "habit-loop": {"alerts": 0, "ci": "SUCCESS", "stale_prs": 2, "has_readme": True},
}

RUNS = [
    ("CI", "completed", "success", "push", "main", 312, 0.05),
    ("Release", "in_progress", None, "workflow_dispatch", "main", 41, 0.02),
    ("CI", "completed", "failure", "pull_request", "fix/border-flicker", 311, 0.4),
    ("CI", "completed", "success", "push", "main", 310, 1.2),
    ("Nightly build", "completed", "success", "schedule", "main", 88, 1.9),
    ("CI", "completed", "cancelled", "pull_request", "feat/gradients", 309, 2.5),
]

DISPATCHABLES = [
    {"id": 7, "name": "Release", "path": ".github/workflows/release.yml", "state": "active", "inputs": [
        {"name": "version", "description": "Version to tag and publish, e.g. 1.4.0", "required": True, "type": "string", "default": "", "options": []},
        {"name": "channel", "description": "Where to publish the build", "required": True, "type": "choice", "default": "stable", "options": ["stable", "beta", "nightly"]},
        {"name": "draft", "description": "Create the GitHub release as a draft", "required": False, "type": "boolean", "default": "true", "options": []},
    ]},
    {"id": 8, "name": "Nightly build", "path": ".github/workflows/nightly.yml", "state": "active", "inputs": []},
]


def build_db(path: Path) -> None:
    sys.path.insert(0, str(ROOT / "src"))
    from repokase.api.health import compute_health
    from repokase.cache import db, store

    conn = db.connect(path)
    aid = store.save_account(conn, VIEWER)
    rows = []
    for i, (name, owner, desc, vis, lang, st, fk, wt, iss, prs, pushed, topics, lic, extra) in enumerate(REPOS):
        r = {
            "node_id": name, "database_id": 5000 + i, "owner": owner, "owner_is_org": owner != VIEWER["login"], "name": name,
            "full_name": f"{owner}/{name}", "description": desc or None,
            "url": f"https://github.com/{owner}/{name}", "visibility": vis,
            "is_archived": False, "is_fork": False, "is_template": False, "is_mirror": False,
            "primary_language": lang, "stargazers": st, "forks": fk, "watchers": wt,
            "open_issues": iss, "open_prs": prs, "default_branch": "main", "license_spdx": lic,
            "disk_kb": 900 + st * 3, "viewer_permission": "ADMIN",
            "pushed_at": iso(pushed), "created_at": iso(pushed + 400), "updated_at": iso(pushed),
            "topics": topics,
        }
        r.update(extra)
        rows.append(r)
    store.replace_repos(conn, aid, rows)
    store.mark_sync(conn, aid, "repos")

    health = {}
    for r in rows:
        sig = SIGNALS.get(r["node_id"], {"alerts": 0, "ci": "SUCCESS", "stale_prs": 0, "has_readme": True})
        health[r["node_id"]] = compute_health(r, sig, NOW)
    store.save_health(conn, aid, health, {k: SIGNALS.get(k) for k in health})

    cats = {name: store.create_category(conn, name) for name in ("Omarchy", "Tools", "Graphics", "Studio North")}
    assign = {
        "Omarchy": ["omarchy-weather", "omarchy-pomodoro", "hyprglow", "dotfiles"],
        "Tools": ["tinygrep", "wayland-screencap", "rss-digest", "kbd-layouts"],
        "Graphics": ["pixel-forge", "shader-lab", "hyprglow"],
        "Studio North": ["infra", "design-tokens", "ci-templates"],
    }
    for cat, repos in assign.items():
        for node in repos:
            store.set_repo_category(conn, aid, node, cats[cat], True)

    store.replace_workflow_runs(conn, aid, "hyprglow", [
        {"id": 90000 + n, "workflow_id": 1, "name": name, "status": status, "conclusion": concl, "event": event,
         "head_branch": branch, "run_number": num, "created_at": iso(ago), "html_url": "https://github.com/"}
        for n, (name, status, concl, event, branch, num, ago) in enumerate(RUNS)
    ])

    store.save_readme(conn, aid, "pixel-forge", {
        "name": "README.md",
        "html_url": "https://github.com/mira-codes/pixel-forge/blob/main/README.md",
        "content": (
            "# Pixel Forge\n\n"
            "A fast, native **pixel-art editor** built with Qt Quick and C++.\n\n"
            "## Highlights\n\n"
            "- **Onion skinning** with customizable tint and frame range\n"
            "- **Indexed palettes** with Lospec import and live color swapping\n"
            "- **Tiled & symmetry drawing** for game sprites and tilesets\n"
            "- **Zero-latency canvas** backed by GPU shaders\n\n"
            "## Quick start\n\n"
            "```sh\n"
            "cmake -B build -DCMAKE_BUILD_TYPE=Release\n"
            "cmake --build build -j\n"
            "./build/pixel-forge\n"
            "```\n\n"
            "## License\n\n"
            "Released under GPL-3.0. Contributions and bug reports are welcome.\n"
        ),
    })
    store.save_readme(conn, aid, "hyprglow", {
        "name": "README.md",
        "html_url": "https://github.com/mira-codes/hyprglow/blob/main/README.md",
        "content": (
            "# hyprglow\n\n"
            "Animated window borders and soft ambient glow effects for **Hyprland**.\n\n"
            "## Installation\n\n"
            "```sh\n"
            "cargo install --locked hyprglow\n"
            "```\n"
        ),
    })

    # 75 days of traffic with a launch spike ~3 weeks ago.
    rnd = random.Random(7)
    today = datetime.now(UTC).date()
    views, clones = [], []
    for d in range(75, -1, -1):
        day = (today - timedelta(days=d)).isoformat()
        base = 40 + 25 * (1 - d / 75)
        spike = 380 * max(0, 1 - abs(d - 22) / 4)
        v = int(base + spike + rnd.randint(-12, 14))
        views.append({"day": day, "count": v, "uniques": int(v * 0.42)})
        c = int(6 + spike * 0.09 + rnd.randint(0, 5))
        clones.append({"day": day, "count": c, "uniques": max(1, int(c * 0.6))})
    store.save_traffic(conn, "mira-codes/hyprglow", "views", views)
    store.save_traffic(conn, "mira-codes/hyprglow", "clones", clones)
    store.save_referrers(conn, "mira-codes/hyprglow", today.isoformat(), [
        {"referrer": "news.ycombinator.com", "count": 812, "uniques": 640},
        {"referrer": "github.com", "count": 233, "uniques": 120},
        {"referrer": "reddit.com", "count": 190, "uniques": 151},
        {"referrer": "omarchy.org", "count": 64, "uniques": 51},
    ])
    store.mark_sync(conn, aid, "traffic")
    store.set_setting(conn, "ui.repoList", {"sortKey": "pushed", "descending": True, "visibility": "all",
                                             "archived": "hide", "forks": "include", "language": "", "owner": "", "health": "any"})
    conn.close()


# --------------------------------------------------------------- one scene
def render(scene: str, db_path: Path, out: Path) -> None:
    theme, width, height = SCENES[scene]
    os.environ["QT_QUICK_CONTROLS_STYLE"] = "Basic"
    os.environ["REPOKASE_THEME_DIR"] = str(THEMES / theme)
    sys.path.insert(0, str(ROOT / "src"))

    import httpx
    import qasync
    from PySide6 import QtQuick  # noqa: F401
    from PySide6.QtCore import Property, QObject, Qt, QTimer
    from PySide6.QtGui import QGuiApplication
    from PySide6.QtQml import QQmlApplicationEngine, qmlRegisterSingletonInstance
    from PySide6.QtTest import QTest

    import repokase
    from repokase.auth.device_flow import TokenSet
    from repokase.auth.token_store import MemoryTokenStore
    from repokase.cache import db
    from repokase.controllers.actions_controller import ActionsController
    from repokase.controllers.auth_controller import AuthController
    from repokase.controllers.code_controller import CodeController
    from repokase.controllers.detail_controller import DetailController
    from repokase.controllers.explore_controller import ExploreController
    from repokase.controllers.inbox_controller import InboxController
    from repokase.controllers.issues_controller import IssuesController
    from repokase.controllers.local_git_controller import LocalGitController
    from repokase.controllers.pulls_controller import PullsController
    from repokase.controllers.releases_controller import ReleasesController
    from repokase.controllers.repo_controller import AccountCache, RepoController
    from repokase.controllers.traffic_controller import TrafficController
    from repokase.controllers.workflows_controller import WorkflowsController
    from repokase.theme.theme import Theme

    app = QGuiApplication(sys.argv[:1])
    app.setDesktopFileName("repokase")
    loop = qasync.QEventLoop(app)
    asyncio.set_event_loop(loop)

    class AppInfo(QObject):
        name = Property(str, lambda s: repokase.APP_NAME, constant=True)
        tagline = Property(str, lambda s: repokase.TAGLINE, constant=True)
        version = Property(str, lambda s: repokase.__version__, constant=True)
        homepage = Property(str, lambda s: repokase.HOMEPAGE, constant=True)
        dataDir = Property(str, lambda s: "~/.local/share/repokase", constant=True)
        qtVersion = Property(str, lambda s: "6", constant=True)
        organization = Property(str, lambda s: repokase.ORGANIZATION, constant=True)
        supportEmail = Property(str, lambda s: repokase.SUPPORT_EMAIL, constant=True)
        created = Property(str, lambda s: repokase.CREATED, constant=True)
        license = Property(str, lambda s: repokase.LICENSE_NAME, constant=True)
        copyright = Property(str, lambda s: repokase.COPYRIGHT, constant=True)
        pysideVersion = Property(str, lambda s: "6", constant=True)
        pythonVersion = Property(str, lambda s: "3", constant=True)
        icon = Property(str, lambda s: str(ROOT / "src" / "repokase" / "assets" / "repokase.svg"), constant=True)
        licenseText = Property(str, lambda s: repokase.LICENSE_NAME, constant=True)
        details = Property(str, lambda s: "", constant=True)
        cacheNotice = Property(str, lambda s: "", constant=True)
        cacheError = Property(str, lambda s: "", constant=True)

    def refuse(request):
        raise httpx.ConnectError("screenshots run offline", request=request)

    http = httpx.AsyncClient(transport=httpx.MockTransport(refuse))
    conn = db.connect(db_path)
    theme_obj = Theme(watch=False)
    auth = AuthController(store=MemoryTokenStore(), http=http, accounts=AccountCache(conn))
    auth._token = TokenSet("demo", scope="notifications,read:org,read:user,repo,workflow")
    repos = RepoController(auth, conn)
    detail = DetailController(auth, repos)
    actions = ActionsController(auth, repos)
    traffic = TrafficController(auth, repos)
    workflows = WorkflowsController(auth, repos, detail)
    issues = IssuesController(auth, repos)
    pulls = PullsController(auth, repos)
    inbox = InboxController(auth)
    code = CodeController(auth, repos)
    releases = ReleasesController(auth, repos)
    explore = ExploreController(auth, repos, detail)
    lg = LocalGitController(repos, detail)
    repos.refresh = lambda: None
    detail.refreshRuns = lambda: None
    detail.refreshReadme = lambda: None
    issues.loadRepo = lambda nid, st="": None
    pulls.loadRepo = lambda nid, st="": None
    inbox.refresh = lambda: None
    code.loadRepo = lambda nid: None
    releases.loadRepo = lambda nid: None
    explore.loadStarred = lambda: None
    explore._check_star = lambda full: asyncio.sleep(0)
    info = AppInfo()
    for cls, name, obj in (
        (AppInfo, "App", info), (Theme, "Theme", theme_obj), (AuthController, "Auth", auth),
        (RepoController, "Repos", repos), (DetailController, "Detail", detail),
        (ActionsController, "Actions", actions), (TrafficController, "Traffic", traffic),
        (WorkflowsController, "Workflows", workflows),
        (IssuesController, "Issues", issues), (PullsController, "Pulls", pulls),
        (InboxController, "Inbox", inbox), (CodeController, "Code", code),
        (ReleasesController, "Releases", releases), (ExploreController, "Explore", explore),
        (LocalGitController, "LocalGit", lg),
    ):
        qmlRegisterSingletonInstance(cls, "Repokase", 1, 0, name, obj)

    engine = QQmlApplicationEngine()
    warnings = []
    engine.warnings.connect(lambda ws: warnings.extend(w.toString() for w in ws))
    engine.load(str(ROOT / "src" / "repokase" / "qml" / "Main.qml"))
    win = engine.rootObjects()[0]
    win.resize(width, height)

    if scene == "sign-in":
        auth._set(state="awaitingUser", user_code="WDJB-MJHT",
                  verification_uri="https://github.com/login/device", expires_at=time.time() + 14 * 60 + 32)
    else:
        auth._viewer = dict(VIEWER)
        auth._state = "signedIn"
        auth.changed.emit()
        auth.signedIn.emit()
    traffic._startup.stop()
    L = repos.property("list")

    def key(k, mod=Qt.NoModifier):
        QTest.keyClick(win, k, mod)
        app.processEvents()

    def walk(item):
        yield item
        for c in item.childItems():
            yield from walk(c)

    def find(prefix):
        return [i for i in walk(win.contentItem()) if i.metaObject().className().startswith(prefix)]

    def select(name):
        key(Qt.Key_Home)
        for _ in range(L.rowOf(name)):
            key(Qt.Key_J)

    def scroll_detail_to(prefix, offset):
        body = [i for i in walk(win.contentItem()) if i.objectName() == "detailBody"][0]
        target = find(prefix)[0]
        flick = body.parentItem().parentItem()
        y = target.mapToItem(body, 0, 0).y() - offset
        flick.setProperty("contentY", max(0, min(y, flick.property("contentHeight") - flick.height())))

    def home_view():
        return [i for i in walk(win.contentItem()) if i.metaObject().className().startswith("HomeView")][0]

    def open_repo_tab(name, tab="overview"):
        hv = home_view()
        from PySide6.QtCore import QMetaObject, Q_ARG
        QMetaObject.invokeMethod(hv, "openRepo", Q_ARG("QVariant", name), Q_ARG("QVariant", tab))
        app.processEvents()

    async def run():
        await asyncio.sleep(0.8)
        inbox._items = [
            {"id": "n1", "unread": True, "reason": "review_requested", "updated_at": iso(0.05),
             "title": "Add GPU shader cache for onion-skin layers", "type": "PullRequest",
             "repo_full_name": "mira-codes/pixel-forge", "number": 142, "html_url": "https://github.com/mira-codes/pixel-forge/pull/142"},
            {"id": "n2", "unread": True, "reason": "mention", "updated_at": iso(0.25),
             "title": "Border glow clips on fractional scale 1.25x", "type": "Issue",
             "repo_full_name": "mira-codes/hyprglow", "number": 88, "html_url": "https://github.com/mira-codes/hyprglow/issues/88"},
            {"id": "n3", "unread": True, "reason": "ci_activity", "updated_at": iso(0.5),
             "title": "Workflow run failed on main: Terraform plan", "type": "CheckSuite",
             "repo_full_name": "studio-north/infra", "number": 0, "html_url": "https://github.com/studio-north/infra/actions"},
        ]
        inbox._loaded = True
        inbox.changed.emit()

        if scene == "hero":
            pass
        elif scene == "inbox":
            key(Qt.Key_2, Qt.ControlModifier)
        elif scene == "repos":
            repos.setProperty("repoViewMode", "split")
            key(Qt.Key_3, Qt.ControlModifier)
            await asyncio.sleep(0.2)
            select("pixel-forge")
        elif scene == "workspace":
            open_repo_tab("pixel-forge", "overview")
            await asyncio.sleep(0.2)
            lg._status = {"exists": True, "path": "/home/mira/Projects/pixel-forge", "branch": "main", "dirty": True, "ahead": 0, "behind": 0}
            lg.statusChanged.emit()
            explore._current_starred = True
            explore.starChanged.emit()
        elif scene == "code":
            code._node_id = "pixel-forge"
            code._ref = "main"
            code._branches = ["main", "feat/onion-cache", "release/1.4"]
            code._tags = ["v1.4.0", "v1.3.2"]
            code._path = "src/canvas"
            code._file = {
                "name": "onion_skin.cpp", "path": "src/canvas/onion_skin.cpp", "size": 1420, "lines": 18,
                "is_binary": False, "html_url": "https://github.com/mira-codes/pixel-forge/blob/main/src/canvas/onion_skin.cpp",
                "content": (
                    "#include \"onion_skin.hpp\"\n\n"
                    "namespace pf {\n\n"
                    "void OnionSkinPass::render(FrameBuffer &fb) {\n"
                    "    const int cur = m_doc->activeFrame();\n"
                    "    for (int delta = -m_prev; delta <= m_next; ++delta) {\n"
                    "        if (delta == 0) continue;\n"
                    "        const auto key = m_doc->frameHash(cur + delta);\n"
                    "        auto *tex = m_cache.find(key);\n"
                    "        if (!tex) {\n"
                    "            tex = m_cache.insert(key, uploadFrame(m_doc->frameAt(cur + delta)));\n"
                    "        }\n"
                    "        drawTinted(fb, *tex, tintFor(delta));\n"
                    "    }\n"
                    "}\n\n"
                    "} // namespace pf"
                ),
            }
            code.changed.emit()
            code.fileChanged.emit()
            open_repo_tab("pixel-forge", "code")
        elif scene == "releases":
            releases._node_id = "pixel-forge"
            releases._items = [
                {"id": 10, "tag_name": "v1.4.0", "name": "v1.4.0 — GPU Onion Skinning", "draft": False, "prerelease": False,
                 "author": "mira-codes", "published_at": iso(3), "html_url": "https://github.com/mira-codes/pixel-forge/releases/tag/v1.4.0",
                 "body": "### Highlights\n- Hardware-accelerated onion skin cache (< 1ms frame scrub)\n- Lospec palette importer with live swatch preview\n- Wayland fractional scaling fixes",
                 "assets": [
                     {"id": 1, "name": "pixel-forge-1.4.0-x86_64.AppImage", "size": 18_400_000, "download_count": 1420, "download_url": "https://github.com/mira-codes/pixel-forge"},
                     {"id": 2, "name": "pixel-forge-1.4.0-1-x86_64.pkg.tar.zst", "size": 9_120_000, "download_count": 685, "download_url": "https://github.com/mira-codes/pixel-forge"},
                 ]},
                {"id": 9, "tag_name": "v1.3.2", "name": "v1.3.2", "draft": False, "prerelease": False,
                 "author": "mira-codes", "published_at": iso(24), "html_url": "https://github.com/mira-codes/pixel-forge/releases/tag/v1.3.2",
                 "body": "Fixes PNG export alpha channel when swapping indexed palettes.", "assets": []},
            ]
            releases.changed.emit()
            open_repo_tab("pixel-forge", "releases")
        elif scene == "explore":
            explore._starred = [
                {"node_id": "s1", "owner": "hyprwm", "name": "Hyprland", "full_name": "hyprwm/Hyprland",
                 "description": "Hyprland is an independent, highly customizable, dynamic tiling Wayland compositor.",
                 "url": "https://github.com/hyprwm/Hyprland", "clone_https": "https://github.com/hyprwm/Hyprland.git",
                 "primary_language": "C++", "stargazers": 24800, "forks": 1120, "license_spdx": "BSD-3-Clause", "pushed_at": iso(0.2)},
                {"node_id": "s2", "owner": "omacom", "name": "omarchy", "full_name": "omacom/omarchy",
                 "description": "Opinionated Arch + Hyprland desktop for developers.",
                 "url": "https://github.com/omacom/omarchy", "clone_https": "https://github.com/omacom/omarchy.git",
                 "primary_language": "Shell", "stargazers": 9400, "forks": 410, "license_spdx": "MIT", "pushed_at": iso(0.5)},
                {"node_id": "s3", "owner": "ghostty-org", "name": "ghostty", "full_name": "ghostty-org/ghostty",
                 "description": "Fast, feature-rich, and cross-platform terminal emulator using platform-native UI and GPU acceleration.",
                 "url": "https://github.com/ghostty-org/ghostty", "clone_https": "https://github.com/ghostty-org/ghostty.git",
                 "primary_language": "Zig", "stargazers": 31200, "forks": 890, "license_spdx": "MIT", "pushed_at": iso(0.1)},
            ]
            explore._starred_set = {"hyprwm/hyprland", "omacom/omarchy", "ghostty-org/ghostty"}
            explore._starred_loaded = True
            explore.changed.emit()
            key(Qt.Key_6, Qt.ControlModifier)
        elif scene == "issues":
            issues._node_id = "pixel-forge"
            issues._items = [
                {"number": 145, "title": "Export sprite sheet with JSON frame metadata", "state": "open", "author": "soren-dev",
                 "labels": [{"name": "enhancement", "color": "#58a6ff"}], "comments": 4, "created_at": iso(2), "updated_at": iso(0.1), "body": ""},
                {"number": 141, "title": "Indexed palette swap resets alpha channel on PNG export", "state": "open", "author": "mira-codes",
                 "labels": [{"name": "bug", "color": "#f85149"}], "comments": 2, "created_at": iso(4), "updated_at": iso(0.4), "body": ""},
            ]
            issues._selected_number = 141
            issues._current = {
                "number": 141, "title": "Indexed palette swap resets alpha channel on PNG export", "state": "open", "author": "mira-codes",
                "labels": [{"name": "bug", "color": "#f85149"}, {"name": "export", "color": "#d29922"}], "comments": 2,
                "created_at": iso(4), "updated_at": iso(0.4), "html_url": "https://github.com/mira-codes/pixel-forge/issues/141",
                "body": "When swapping an indexed palette right before **Export → PNG**, transparent pixels at index `0` become opaque black.\n\n### Steps to reproduce\n1. Open a sprite with transparent background\n2. Swap palette from the side rail\n3. Export as PNG",
            }
            issues._comments = [
                {"id": 1, "author": "soren-dev", "created_at": iso(2), "kind": "comment",
                 "body": "Confirmed on Wayland + Qt 6.12. Looks like `PaletteBuffer::remap()` overwrites the alpha byte when index 0 is re-bound."},
            ]
            issues.changed.emit()
            issues.detailChanged.emit()
            open_repo_tab("pixel-forge", "issues")
        elif scene == "pr-diff":
            from repokase.api.pulls import parse_patch
            pulls._node_id = "pixel-forge"
            pulls._selected_number = 142
            pulls._current = {
                "number": 142, "title": "Add GPU shader cache for onion-skin layers", "state": "open", "draft": False, "merged": False,
                "author": "soren-dev", "head_ref": "feat/onion-cache", "base_ref": "main",
                "commits": 3, "additions": 48, "deletions": 11, "changed_files": 2, "mergeable": True,
                "created_at": iso(1), "updated_at": iso(0.05), "html_url": "https://github.com/mira-codes/pixel-forge/pull/142",
                "body": "Caches rendered onion-skin textures per frame hash so scrubbing 60fps animations stays flat at < 1ms.",
            }
            pulls._checks = [
                {"id": 1, "name": "build-linux", "status": "completed", "conclusion": "success"},
                {"id": 2, "name": "unit-tests", "status": "completed", "conclusion": "success"},
            ]
            pulls._files = [
                {"filename": "src/canvas/onion_skin.cpp", "status": "modified", "additions": 34, "deletions": 8, "changes": 42, "has_patch": True,
                 "lines": parse_patch(
                     "@@ -42,10 +42,14 @@ void OnionSkinPass::render(FrameBuffer &fb) {\n"
                     "   for (int delta = -m_prev; delta <= m_next; ++delta) {\n"
                     "     if (delta == 0) continue;\n"
                     "-    auto tex = uploadFrame(m_doc->frameAt(cur + delta));\n"
                     "-    drawTinted(fb, tex, tintFor(delta));\n"
                     "+    const auto key = m_doc->frameHash(cur + delta);\n"
                     "+    auto *tex = m_cache.find(key);\n"
                     "+    if (!tex) tex = m_cache.insert(key, uploadFrame(m_doc->frameAt(cur + delta)));\n"
                     "+    drawTinted(fb, *tex, tintFor(delta));\n"
                     "   }\n"
                     " }"
                 )},
            ]
            pulls.changed.emit()
            pulls.detailChanged.emit()
            open_repo_tab("pixel-forge", "pulls")
            await asyncio.sleep(0.2)
            pr_tab = [i for i in walk(win.contentItem()) if i.metaObject().className().startswith("PullsTab")][0]
            pr_tab.setProperty("subTab", "files")
        elif scene == "actions-logs":
            workflows._inspect_node_id = "hyprglow"
            workflows._inspected_run = {"id": 90002, "name": "CI", "status": "completed", "conclusion": "failure", "event": "pull_request", "head_branch": "fix/border-flicker", "run_number": 311, "created_at": iso(0.4), "html_url": "https://github.com/mira-codes/hyprglow/actions/runs/90002"}
            workflows._jobs = [
                {"id": 501, "name": "fmt & clippy", "status": "completed", "conclusion": "success", "steps": [{"number": 1, "name": "Checkout", "conclusion": "success"}, {"number": 2, "name": "cargo clippy", "conclusion": "success"}]},
                {"id": 502, "name": "cargo test (x86_64-linux)", "status": "completed", "conclusion": "failure", "steps": [
                    {"number": 1, "name": "Checkout", "conclusion": "success"},
                    {"number": 2, "name": "Build workspace", "conclusion": "success"},
                    {"number": 3, "name": "Run unit tests", "conclusion": "failure"},
                ]},
            ]
            workflows._selected_job_id = 502
            workflows._job_log = (
                "2026-12-22T14:11:02Z   Compiling hyprglow v0.8.2 (/home/runner/work/hyprglow)\n"
                "2026-12-22T14:11:08Z    Finished `test` profile [unoptimized + debuginfo] target(s) in 6.14s\n"
                "2026-12-22T14:11:08Z     Running unittests src/lib.rs\n"
                "2026-12-22T14:11:08Z test shader::test_corner_radius ... ok\n"
                "2026-12-22T14:11:08Z test shader::test_fractional_scale_125 ... FAILED\n"
                "2026-12-22T14:11:08Z\n"
                "2026-12-22T14:11:08Z failures:\n"
                "2026-12-22T14:11:08Z ---- shader::test_fractional_scale_125 stdout ----\n"
                "2026-12-22T14:11:08Z thread 'shader::test_fractional_scale_125' panicked at src/shader.rs:118:9:\n"
                "2026-12-22T14:11:08Z assertion `left == right` failed: expected physical border width 3, got 2\n"
                "2026-12-22T14:11:08Z   left: 2\n"
                "2026-12-22T14:11:08Z  right: 3\n"
                "2026-12-22T14:11:08Z\n"
                "2026-12-22T14:11:08Z test result: FAILED. 27 passed; 1 failed; 0 ignored\n"
            )
            workflows.inspectorChanged.emit()
            open_repo_tab("hyprglow", "actions")
        elif scene in ("theme-tokyo-night", "theme-latte"):
            # Same Needs Attention view as hero.png so the site's live theme switcher
            # repaints in place without changing layout or aspect ratio.
            pass
        elif scene == "details-traffic":
            open_repo_tab("hyprglow", "insights")
            await asyncio.sleep(0.3)
            chart = find("RkLineChart")[0]
            chart.setProperty("hover", chart.property("n") - 23)
        elif scene == "run-workflow":
            open_repo_tab("hyprglow", "actions")
            await asyncio.sleep(0.3)
            workflows._set(dispatchables=DISPATCHABLES, branches=["main", "feat/gradients", "fix/border-flicker"],
                           default_branch="main", loaded_for="hyprglow", loading=False)
            workflows.loadDispatch = lambda node_id: None
            from PySide6.QtCore import QMetaObject, Q_ARG
            dialog = [o for o in win.findChildren(QObject) if o.metaObject().className().startswith("WorkflowDialog")][0]
            QMetaObject.invokeMethod(dialog, "start", Q_ARG("QVariant", "hyprglow"))
            await asyncio.sleep(0.3)
            dialog.setProperty("values", {"version": "1.4.0", "channel": "stable", "draft": "true"})
        elif scene == "bulk":
            key(Qt.Key_3, Qt.ControlModifier)
            await asyncio.sleep(0.2)
            L.setProperty("sortKey", "name")
            await asyncio.sleep(0.2)
            for name in ("advent-of-code", "hackathon-2024", "kbd-layouts", "rss-digest"):
                repos.setMarked(name, True)
            select("hackathon-2024")
        elif scene == "narrow":
            open_repo_tab("pixel-forge", "overview")
        await asyncio.sleep(0.6)
        win.grabWindow().save(str(out))
        if warnings:
            print("\n".join(warnings), file=sys.stderr)
        app.quit()

    asyncio.ensure_future(run())
    with loop:
        loop.run_forever()
    conn.close()
    sys.exit(1 if warnings else 0)


def main() -> int:
    if len(sys.argv) > 2 and sys.argv[1] == "--render":
        render(sys.argv[2], Path(sys.argv[3]), Path(sys.argv[4]))
        return 0
    scenes = sys.argv[1:] or list(SCENES)
    OUT.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="repokase-shots-"))
    try:
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", XDG_DATA_HOME=str(work), XDG_CONFIG_HOME=str(work / "cfg"))
        for scene in scenes:
            db_path = work / f"{scene}.db"
            build_db(db_path)
            raw = work / f"{scene}.png"
            proc = subprocess.run([sys.executable, __file__, "--render", scene, str(db_path), str(raw)], env=env,
                                  capture_output=True, text=True, timeout=120)
            if proc.returncode != 0 or not raw.exists():
                print(f"{scene}: FAILED\n{proc.stderr}", file=sys.stderr)
                return 1
            final = OUT / f"{scene}.png"
            if shutil.which("magick"):
                subprocess.run(["magick", str(raw), "-strip", "-define", "png:compression-level=9", str(final)], check=True)
            else:
                shutil.copy(raw, final)
            print(f"{scene}: {final.relative_to(ROOT)} ({final.stat().st_size // 1024} KB)")
    finally:
        shutil.rmtree(work, ignore_errors=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
