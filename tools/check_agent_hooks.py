"""Offline integration test for opt-in agent adapters on Windows.

Run with Python 3.10+, PyYAML, Node 18+, PowerShell 5.1 and pwsh 7.
Uses its own temporary LOCALAPPDATA, never agent settings or real sessions.
"""
import asyncio
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
import sys
import tempfile
import time
from unittest.mock import patch

import yaml

ROOT = Path(__file__).resolve().parents[1]
AGENTS = ROOT / "agents"
SESSION = "synthetic-session-фикс"
HASH = hashlib.sha256(SESSION.encode()).hexdigest()
PROJECT = "Пример проекта"
UNSAVED = "private-synthetic-test-value"
EXTRA = dict(prompt=UNSAVED, tool_input={"command": UNSAVED}, user_id=UNSAVED,
             message=UNSAVED, lastUserInput=UNSAVED, response=UNSAVED)


def new_lease(provider, age=0):
    folder = Path(os.environ["LOCALAPPDATA"]) / "IslandBot" / "signals" / provider
    folder.mkdir(parents=True, exist_ok=True)
    marker = folder / "active"
    marker.write_text("1", encoding="utf-8")
    at = time.time() - age
    os.utime(marker, (at, at))
    return folder


def check(folder, phase, **extra):
    files = [f for f in folder.iterdir() if f.name != "active"]
    if phase is None:
        assert not files, files
        return
    assert len(files) == 1 and re.fullmatch(r"[a-f0-9]{32}\.json", files[0].name), files
    raw = files[0].read_text(encoding="utf-8")
    assert SESSION not in raw and UNSAVED not in raw and len(raw.encode()) <= 4096, raw
    assert json.loads(raw) == {"session": HASH, "phase": phase, **extra}, raw
    files[0].unlink()


def run(argv, data):
    result = subprocess.run(argv, input=json.dumps(data, ensure_ascii=False).encode(),
                            capture_output=True, check=False, timeout=20)
    assert not result.returncode and not result.stderr, (argv, result.stderr)
    return result.stdout.decode("utf-8").strip()


def test_shell(shell):
    cwd = "C:\\parent\\" + PROJECT + "\\"
    sources = {
        "cursor": dict(conversation_id=SESSION, workspace_roots=[cwd]),
        "antigravity": dict(conversationId=SESSION, workspacePaths=[cwd]),
        "claude": dict(session_id=SESSION, cwd=cwd),
        "gemini": dict(session_id=SESSION, cwd=cwd),
    }
    for provider, fields in sources.items():
        args = [shell, "-NoLogo", "-NonInteractive", "-NoProfile", "-File",
                str(AGENTS / "island.ps1"), "-Agent", provider, "-Phase"]
        for phase in ["start", "step", "done"] + (["attention"] if provider == "claude" else []):
            folder = new_lease(provider)
            tool = "Read" if phase == "step" else ""
            key = "toolName" if provider == "antigravity" else "tool_name"
            out = run(args + [phase], {**fields, **EXTRA, key: tool})
            expected = {"continue": True} if provider == "cursor" and phase == "start" else {}
            assert json.loads(out) == expected, out
            check(folder, phase, project=PROJECT, tool=tool)
    folder = new_lease("cursor")
    args[-2] = "cursor"
    out = run(args + ["done"], {**sources["cursor"], "status": "aborted", "tool_name": "bad name"})
    assert json.loads(out) == {}
    check(folder, "cancel", project=PROJECT, tool="")
    folder = new_lease("cursor", age=60)
    assert json.loads(run(args + ["start"], sources["cursor"])) == {"continue": True}
    check(folder, None)
    print(shell, "Claude, Cursor, Gemini and Antigravity OK", flush=True)


def test_opencode():
    # Load the shipped ES module independently of the host's package.json.
    js = """
    import { readFile } from 'node:fs/promises';
    const source = await readFile(process.argv[1]);
    const { IslandBot } = await import('data:text/javascript;base64,' + source.toString('base64'));
    const input = JSON.parse(await new Response(process.stdin).text());
    const observer = await IslandBot({directory:input.directory});
    if(await observer.event({event: input.event}) !== undefined) throw Error('unexpected hook response');
    """
    for kind, status, phase, age in [
        ("session.status", "busy", "step", 0),
        ("permission.asked", None, "attention", 0),
        ("question.asked", None, "attention", 0),
        ("session.status", "idle", "done", 0),
        ("session.error", None, "cancel", 0),
        ("message.updated", None, None, 0),
        ("session.status", "busy", None, 60),
    ]:
        folder = new_lease("opencode", age)
        event = {"type":kind, "properties":dict(**EXTRA, sessionID=SESSION, status={"type":status})}
        out = run(["node", "--input-type=module", "-e", js, str(AGENTS / "islandbot.js")],
                  {"event":event, "directory":"C:/parent/" + PROJECT})
        assert not out
        check(folder, phase, project=PROJECT)
    print("OpenCode OK", flush=True)


def test_hermes():
    manifest = yaml.safe_load((AGENTS / "hermes/HOOK.yaml").read_text(encoding="utf-8-sig"))
    assert manifest["name"] == "islandbot" and isinstance(manifest["description"], str)
    assert manifest["events"] == ["agent:start", "agent:step", "agent:end"]
    handle = runpy.run_path(str(AGENTS / "hermes/handler.py"))["handle"]
    for event, phase, age in [
        ("agent:start", "start", 0), ("agent:step", "step", 0), ("agent:end", "done", 0),
        ("agent:start", None, 60), ("unknown", None, 0),
    ]:
        folder = new_lease("hermes", age)
        assert asyncio.run(handle(event, dict(session_id=SESSION, **EXTRA))) is None
        check(folder, phase)
    print("Hermes OK", flush=True)


if __name__ == "__main__":
    if not __debug__:
        sys.exit("Run without -O to enable assertions")
    tmp = ROOT / ".tools"
    tmp.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=tmp, prefix="agent-hooks-") as folder:
        with patch.dict(os.environ, {"LOCALAPPDATA": folder}):
            test_hermes()
            test_opencode()
            for exe in ["powershell.exe", "pwsh.exe"]:
                test_shell(exe)
