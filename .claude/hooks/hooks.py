"""Claude Code hook entry points for Crowd (see .claude/AI_DEV_SYSTEM.md).

    python .claude/hooks/hooks.py session-start   # SessionStart: stamp + one status line
    python .claude/hooks/hooks.py stop            # Stop: the completion gate

The Stop gate is cheap and deterministic. It never runs the checks itself (flutter
analyze alone takes ~90 s); it only compares file times:

  code files changed in this session, newer than the last PASSING verify.py run
  => block once, telling Claude to run verify.py.

`stop_hook_active` (Claude is already continuing because of this gate) always passes,
so the gate can fire at most once per stop and can never loop.
"""
import json
import subprocess
import sys
import time
from pathlib import Path

sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # Windows pipes default to cp125x

HOOKS = Path(__file__).resolve().parent
ROOT = HOOKS.parents[1]
STATE = ROOT / ".claude" / "state"
VERIFY_STAMP = STATE / "verify.json"

# What counts as "code" for the gate. Docs, eval output and corpus do not.
CODE_PREFIXES = ("lib/", "test/", "android/", "ios/", "tools/", "scripts/", "supabase/",
                 ".claude/hooks/", ".github/")
CODE_FILES = ("pubspec.yaml", "analysis_options.yaml", "Makefile")
IGNORED_PARTS = ("/build/", "/.dart_tool/", "/.gradle/", "__pycache__", "tools/results/")


def git(*args):
    r = subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True,
                       encoding="utf-8", errors="replace")
    return r.stdout if r.returncode == 0 else ""


def changed_paths():
    """Dirty + untracked paths, relative to the repo root."""
    out = git("status", "--porcelain", "-z", "--untracked-files=all")
    paths, entries, i = [], out.split("\0"), 0
    while i < len(entries):
        e = entries[i]
        if len(e) > 3:
            paths.append(e[3:])
            if e[0] in "RC":  # rename/copy: the next entry is the old path
                i += 1
        i += 1
    return paths


def is_code(p):
    p = p.replace("\\", "/")
    if any(part in p for part in IGNORED_PARTS):
        return False
    return p.startswith(CODE_PREFIXES) or p in CODE_FILES


def session_file(session_id):
    return STATE / f"session-{session_id or 'unknown'}.start"


def read_input():
    try:
        return json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        return {}


def session_start():
    data = read_input()
    STATE.mkdir(parents=True, exist_ok=True)
    f = session_file(data.get("session_id"))
    if not f.exists():  # resume/compact keep the original start
        f.write_text(str(time.time()))
    cutoff = time.time() - 14 * 86400
    for old in STATE.glob("session-*.start"):
        if old.stat().st_mtime < cutoff:
            old.unlink(missing_ok=True)

    branch = git("branch", "--show-current").strip() or "(detached)"
    sha = git("rev-parse", "--short", "HEAD").strip()
    version = "?"
    for line in (ROOT / "pubspec.yaml").read_text(encoding="utf-8").splitlines():
        if line.startswith("version:"):
            version = line.split(":", 1)[1].strip()
            break
    dirty = len(changed_paths())
    last = "never"
    if VERIFY_STAMP.exists():
        s = json.loads(VERIFY_STAMP.read_text(encoding="utf-8"))
        age_h = (time.time() - s.get("time", 0)) / 3600
        last = f"{'PASS' if s.get('ok') else 'FAIL'} {age_h:.1f} h ago"
    print(f"Crowd {version} @ {branch} {sha} | {dirty} dirty files | last verify: {last} | "
          f"dev system: .claude/AI_DEV_SYSTEM.md")


def stop():
    data = read_input()
    if data.get("stop_hook_active"):
        return
    f = session_file(data.get("session_id"))
    if not f.exists():
        return  # no SessionStart stamp: we cannot tell our edits from the user's
    start = float(f.read_text())

    touched = []
    for p in changed_paths():
        if not is_code(p):
            continue
        full = ROOT / p
        if full.is_file() and full.stat().st_mtime > start:
            touched.append((full.stat().st_mtime, p))
    if not touched:
        return
    newest = max(t for t, _ in touched)

    stamp = json.loads(VERIFY_STAMP.read_text(encoding="utf-8")) if VERIFY_STAMP.exists() else {}
    if stamp.get("ok") and stamp.get("time", 0) >= newest:
        return

    if not stamp or stamp.get("time", 0) < newest:
        why = "no verify run since the last code edit"
    else:
        why = "the last verify FAILED: " + "; ".join(stamp.get("failed", []))[:400]
    names = ", ".join(p for _, p in sorted(touched, reverse=True)[:5])
    reason = (f"Completion gate: {len(touched)} code file(s) changed this session ({names}) and {why}. "
              "Run `python .claude/hooks/verify.py` and fix what fails before reporting done. "
              "If you are stopping to ask the owner something or you are blocked, say that plainly "
              "and stop — this gate will not fire twice in a row.")
    print(json.dumps({"decision": "block", "reason": reason}))


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    try:
        {"session-start": session_start, "stop": stop}[cmd]()
    except KeyError:
        sys.exit(f"unknown hook command: {cmd!r}")
    except Exception as e:  # a broken gate must never trap the session
        print(f"crowd hook {cmd} error (ignored): {e}", file=sys.stderr)
