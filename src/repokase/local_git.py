"""Local Git integration: detect cloned repos, read branch/dirty status, clone, open terminal."""

from __future__ import annotations

import asyncio
import os
import re
import shutil
import subprocess
from pathlib import Path

_REMOTE_REPO = re.compile(r"github\.com[:/]([^/\s]+/[^/\s]+?)(?:\.git)?$", re.IGNORECASE)


def default_projects_dir() -> str:
    for candidate in (Path.home() / "Projects", Path.home() / "Code", Path.home() / "src"):
        if candidate.is_dir():
            return str(candidate)
    return str(Path.home() / "Projects")


def parse_github_remote(url: str) -> str:
    """Extract lowercase `owner/name` from a GitHub HTTPS or SSH remote URL."""
    m = _REMOTE_REPO.search((url or "").strip())
    return m.group(1).lower() if m else ""


def _read_origin_url(git_dir: Path) -> str:
    cfg = git_dir / "config"
    if not cfg.is_file():
        return ""
    try:
        text = cfg.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return ""
    in_origin = False
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("["):
            in_origin = s.lower() == '[remote "origin"]'
        elif in_origin and s.lower().startswith("url"):
            _, _, val = s.partition("=")
            return val.strip()
    return ""


def scan_local_repos(projects_dir: str) -> dict[str, str]:
    """Map lowercase `owner/name` (and fallback repo folder name) -> local directory path."""
    root = Path(projects_dir).expanduser()
    if not root.is_dir():
        return {}
    found: dict[str, str] = {}
    try:
        entries = list(root.iterdir())
    except OSError:
        return {}
    for entry in entries:
        if not entry.is_dir() or entry.name.startswith("."):
            continue
        git_dir = entry / ".git"
        if not git_dir.exists():
            continue
        if git_dir.is_dir():
            remote = parse_github_remote(_read_origin_url(git_dir))
            if remote:
                found[remote] = str(entry)
        # Also keep a folder-name fallback under a distinct key prefix
        found.setdefault(f"name:{entry.name.lower()}", str(entry))
    return found


def lookup_local_path(index: dict[str, str], full_name: str) -> str:
    low = (full_name or "").lower()
    if low in index:
        return index[low]
    repo_name = low.partition("/")[2]
    return index.get(f"name:{repo_name}", "") if repo_name else ""


async def git_status(path: str) -> dict:
    """Return {'branch': str, 'dirty': bool, 'ahead': int, 'behind': int} for a local clone."""
    if not path or not Path(path).is_dir():
        return {"exists": False, "path": "", "branch": "", "dirty": False, "ahead": 0, "behind": 0}
    try:
        proc = await asyncio.create_subprocess_exec(
            "git",
            "-C",
            path,
            "status",
            "--porcelain=v2",
            "--branch",
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )
        out, _ = await asyncio.wait_for(proc.communicate(), timeout=5.0)
    except (OSError, asyncio.TimeoutError):
        return {"exists": True, "path": path, "branch": "", "dirty": False, "ahead": 0, "behind": 0}
    if proc.returncode != 0:
        return {"exists": True, "path": path, "branch": "", "dirty": False, "ahead": 0, "behind": 0}
    branch = ""
    ahead = behind = 0
    dirty = False
    for line in out.decode("utf-8", errors="replace").splitlines():
        if line.startswith("# branch.head "):
            branch = line[len("# branch.head ") :].strip()
        elif line.startswith("# branch.ab "):
            parts = line[len("# branch.ab ") :].split()
            if len(parts) >= 2:
                try:
                    ahead = abs(int(parts[0]))
                    behind = abs(int(parts[1]))
                except ValueError:
                    pass
        elif line and not line.startswith("#"):
            dirty = True
    return {"exists": True, "path": path, "branch": branch, "dirty": dirty, "ahead": ahead, "behind": behind}


async def clone_repo(url: str, dest_dir: str) -> tuple[bool, str]:
    """Clone `url` into `dest_dir`. Returns (ok, error_message)."""
    dest = Path(dest_dir).expanduser()
    if dest.exists():
        return False, f"Folder already exists: {dest}"
    dest.parent.mkdir(parents=True, exist_ok=True)
    try:
        proc = await asyncio.create_subprocess_exec(
            "git",
            "clone",
            url,
            str(dest),
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )
        _, err = await proc.communicate()
    except OSError as exc:
        return False, f"Could not run git: {exc}"
    if proc.returncode != 0:
        msg = err.decode("utf-8", errors="replace").strip().splitlines()
        return False, (msg[-1] if msg else f"git clone exited with code {proc.returncode}")
    return True, ""


def open_in_terminal(path: str) -> tuple[bool, str]:
    """Launch the user's terminal emulator inside `path` (Omarchy + generic Linux)."""
    target = Path(path).expanduser()
    if not target.is_dir():
        return False, f"Directory does not exist: {target}"
    candidates: list[list[str]] = []
    if shutil.which("xdg-terminal-exec"):
        candidates.append(["xdg-terminal-exec", f"--dir={target}"])
    env_term = os.environ.get("TERMINAL")
    if env_term and shutil.which(env_term):
        candidates.append([env_term])
    for term in ("ghostty", "alacritty", "kitty", "foot", "wezterm", "gnome-terminal", "konsole", "xterm"):
        if shutil.which(term):
            if term == "alacritty":
                candidates.append([term, "--working-directory", str(target)])
            elif term == "kitty":
                candidates.append([term, "--directory", str(target)])
            elif term == "foot":
                candidates.append([term, "--working-directory", str(target)])
            elif term == "wezterm":
                candidates.append([term, "start", "--cwd", str(target)])
            else:
                candidates.append([term])
    for cmd in candidates:
        try:
            subprocess.Popen(cmd, cwd=str(target), start_new_session=True)
            return True, ""
        except OSError:
            continue
    return False, "No supported terminal emulator found (set $TERMINAL or install xdg-terminal-exec)."
