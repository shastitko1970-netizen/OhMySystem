"""Opt-in Hermes gateway observer. No transcript or message content is saved."""
import hashlib
import json
import os
import uuid
import time
from pathlib import Path


async def handle(event_type: str, context: dict):
    phase = {"agent:start": "start", "agent:step": "step", "agent:end": "done"}.get(event_type)
    sid = context.get("session_id") if isinstance(context, dict) else None
    if not phase or not isinstance(sid, str) or not sid or not os.getenv("LOCALAPPDATA"):
        return
    root = Path(os.environ["LOCALAPPDATA"]) / "IslandBot" / "signals" / "hermes"
    if not root.is_dir():
        return
    tmp = root / (uuid.uuid4().hex + ".tmp")
    try:
        if time.time() - (root / "active").stat().st_mtime > 35:
            return
        data = {"session": hashlib.sha256(sid.encode()).hexdigest(), "phase": phase}
        tmp.write_text(json.dumps(data), encoding="utf-8")
        tmp.rename(tmp.with_suffix(".json"))
    except (OSError, UnicodeError):
        pass
