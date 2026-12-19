#!/usr/bin/env python3
"""
Watches dev-server files and automatically re-runs scripts/test_api.py on every save.
Works alongside server.py's built-in hot reload so you see live test feedback without restarting!
"""

import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WATCH_FILES = [
    ROOT / "dev-server" / "config.py",
    ROOT / "dev-server" / "db.py",
    ROOT / "dev-server" / "handlers.py",
    ROOT / "dev-server" / "public" / "index.html",
    ROOT / "scripts" / "test_api.py",
]
BASE_URL = sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:8080"


def snap() -> dict[str, float]:
    return {str(p): (p.stat().st_mtime if p.exists() else 0.0) for p in WATCH_FILES}


def run_tests(reason: str) -> None:
    print(f"\n>>> [{time.strftime('%H:%M:%S')}] Change detected ({reason}) — waiting for hot-reload & testing...", flush=True)
    time.sleep(0.7)  # allow server watcher (0.35s) to reload cleanly
    subprocess.run([sys.executable, str(ROOT / "scripts" / "test_api.py"), BASE_URL], check=False)


def main() -> None:
    print(f"Watching {len(WATCH_FILES)} files for live edits (Ctrl+C to stop)...", flush=True)
    last = snap()
    run_tests("initial run")
    while True:
        time.sleep(0.4)
        cur = snap()
        for path, mtime in cur.items():
            if mtime != last.get(path, 0.0):
                last = cur
                run_tests(Path(path).name)
                break


if __name__ == "__main__":
    main()
