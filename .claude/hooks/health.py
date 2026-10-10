"""Health check for the Crowd AI dev system. Changes nothing (the hook self-test uses a
throwaway session id and removes its stamp).

    python .claude/hooks/health.py

Prints PASS / WARN / FAIL lines; exit 1 on any FAIL.
"""
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # Windows pipes default to cp125x

ROOT = Path(__file__).resolve().parents[2]
CLAUDE = ROOT / ".claude"
WIN = sys.platform == "win32"
MIN_CLI = (2, 1, 200)  # older terminals miss agent fields/hook features this setup relies on
KNOWN_TOOLS = {"Read", "Edit", "Write", "Grep", "Glob", "Bash", "PowerShell", "WebSearch",
               "WebFetch", "Agent", "NotebookEdit", "TodoWrite", "SendMessage"}
MODELS = {"inherit", "sonnet", "opus", "haiku", "fable"}
COLORS = {"red", "blue", "green", "yellow", "purple", "orange", "pink", "cyan"}
# Named in docs on purpose although they may not exist (local-only or deny-listed).
OPTIONAL_PATHS = (".claude/state", ".claude/worktrees", ".claude/settings.local.json",
                  "android/key.properties")
HOOK_EVENTS = {"SessionStart", "SessionEnd", "UserPromptSubmit", "Stop", "SubagentStop",
               "PreToolUse", "PostToolUse", "PostToolUseFailure", "Notification", "PreCompact"}
fails = 0


def out(level, msg):
    global fails
    fails += level == "FAIL"
    print(f"{level:<5} {msg}")


def frontmatter(path):
    import yaml
    text = path.read_text(encoding="utf-8")
    m = re.match(r"^---\r?\n(.*?)\r?\n---\r?\n", text, re.S)
    if not m:
        raise ValueError("no frontmatter")
    return yaml.safe_load(m.group(1)) or {}, text[m.end():]


def check_agents():
    total = 0
    files = sorted((CLAUDE / "agents").glob("*.md"))
    for f in files:
        try:
            fm, body = frontmatter(f)
        except Exception as e:
            out("FAIL", f"agent {f.name}: {e}")
            continue
        problems = []
        if fm.get("name") != f.stem:
            problems.append(f"name {fm.get('name')!r} != file name")
        desc = fm.get("description") or ""
        if len(desc) < 80:
            problems.append("description too short to trigger delegation")
        total += len(desc)
        tools = [t.strip() for t in str(fm.get("tools", "")).split(",") if t.strip()]
        unknown = [t for t in tools if t.split("(")[0] not in KNOWN_TOOLS]
        if unknown:
            problems.append(f"unknown tools {unknown}")
        if fm.get("model") and fm["model"] not in MODELS:
            problems.append(f"model {fm['model']!r}")
        if fm.get("color") and fm["color"] not in COLORS:
            problems.append(f"color {fm['color']!r}")
        if len(body.strip()) < 200:
            problems.append("body too thin")
        out("FAIL" if problems else "PASS", f"agent {f.stem}" + (": " + "; ".join(problems) if problems else ""))
    # 15k tokens is the documented warning threshold for all descriptions together.
    out("PASS" if total < 30000 else "WARN", f"{len(files)} agents, descriptions {total} chars (~{total // 4} tokens)")


def check_skills():
    for d in sorted(p for p in (CLAUDE / "skills").iterdir() if p.is_dir()):
        f = d / "SKILL.md"
        if not f.exists():
            out("FAIL", f"skill {d.name}: no SKILL.md")
            continue
        try:
            fm, body = frontmatter(f)
        except Exception as e:
            out("FAIL", f"skill {d.name}: {e}")
            continue
        desc = (fm.get("description") or "") + (fm.get("when_to_use") or "")
        problems = []
        if fm.get("name", d.name) != d.name:
            problems.append("name != dir")
        if not desc:
            problems.append("no description")
        if len(desc) > 1536:
            problems.append(f"description {len(desc)} > 1536 chars (truncated in listing)")
        kind = "command" if fm.get("disable-model-invocation") else "auto"
        out("FAIL" if problems else "PASS", f"skill {d.name} ({kind})" + (": " + "; ".join(problems) if problems else ""))


def check_settings():
    try:
        s = json.loads((CLAUDE / "settings.json").read_text(encoding="utf-8"))
    except Exception as e:
        out("FAIL", f"settings.json: {e}")
        return
    out("PASS", "settings.json parses")
    for event, groups in s.get("hooks", {}).items():
        if event not in HOOK_EVENTS:
            out("WARN", f"hook event {event} not in the known list — check spelling")
        for g in groups:
            for h in g.get("hooks", []):
                cmd = h.get("command", "")
                # Run it the way Claude Code does (bash on Windows too): a backslash path
                # that bash eats shows up here as exit 127, not as a silent no-op.
                payload = {"session_id": "healthcheck-selftest", "stop_hook_active": True,
                           "tool_name": "Bash", "tool_input": {"command": "echo"}}
                env = dict(os.environ, CLAUDE_PROJECT_DIR=str(ROOT))
                bash_bin = shutil.which("bash") or (r"C:\Program Files\Git\bin\bash.exe" if Path(r"C:\Program Files\Git\bin\bash.exe").exists() else "bash")
                r = subprocess.run([bash_bin, "-c", cmd], input=json.dumps(payload), capture_output=True,
                                   text=True, cwd=ROOT, env=env, timeout=60)
                ok = r.returncode == 0
                out("PASS" if ok else "FAIL", f"hook {event}: `{cmd[:70]}` exit {r.returncode}"
                    + ("" if ok else f" {r.stderr.strip()[:150]}"))
    (CLAUDE / "state" / "session-healthcheck-selftest.start").unlink(missing_ok=True)
    env = s.get("env", {})
    teams = env.get("CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS") == "1"
    out("PASS", f"Agent Teams {'enabled (experimental, optional)' if teams else 'disabled'}")


def run_hook(args, payload):
    r = subprocess.run([sys.executable, str(CLAUDE / "hooks" / "hooks.py"), *args],
                       input=json.dumps(payload), capture_output=True, text=True, cwd=ROOT)
    return r.returncode, r.stdout.strip(), r.stderr.strip()


def check_hooks_run():
    sid = "healthcheck-selftest"
    code, so, se = run_hook(["session-start"], {"session_id": sid})
    stamp = CLAUDE / "state" / f"session-{sid}.start"
    out("PASS" if code == 0 and so.startswith("Crowd ") and stamp.exists() else "FAIL",
        f"hooks.py session-start: {so[:100] or se[:200]}")
    code, so, se = run_hook(["stop"], {"session_id": sid, "stop_hook_active": True})
    out("PASS" if code == 0 and not so else "FAIL", "hooks.py stop honours stop_hook_active (no loop)")
    code, so, se = run_hook(["stop"], {"session_id": sid})
    ok = code == 0 and (not so or json.loads(so).get("decision") == "block")
    out("PASS" if ok else "FAIL", f"hooks.py stop gate output valid ({'blocks' if so else 'passes'} right now)")
    stamp.unlink(missing_ok=True)
    r = subprocess.run([sys.executable, str(CLAUDE / "hooks" / "verify.py"), "--dry-run"],
                       capture_output=True, text=True, cwd=ROOT)
    out("PASS" if r.returncode == 0 else "FAIL", "verify.py --dry-run runs")


def check_paths():
    """Backticked repo paths in CLAUDE.md, skills and agents must exist."""
    docs = [ROOT / "CLAUDE.md", CLAUDE / "AI_DEV_SYSTEM.md", *CLAUDE.glob("skills/*/SKILL.md"),
            *CLAUDE.glob("agents/*.md")]
    pat = re.compile(r"`((?:lib|test|tools|scripts|docs|work|android|ios|supabase|corpus|\.claude)/[^`\s]*)`")
    missing = set()
    for d in docs:
        if not d.exists():
            continue
        for p in pat.findall(d.read_text(encoding="utf-8")):
            p = p.rstrip(".,:;)")
            if any(c in p for c in "<>*{}$") or p.startswith(OPTIONAL_PATHS):
                continue
            if not (ROOT / p).exists():
                missing.add(f"{p} (in {d.relative_to(ROOT)})")
    for m in sorted(missing):
        out("FAIL", f"referenced path missing: {m}")
    if not missing:
        out("PASS", "every path referenced in CLAUDE.md / skills / agents exists")


def check_tools():
    for tool in ("git", "flutter", "dart", "gh", "graphify"):
        out("PASS" if shutil.which(tool) else "WARN", f"{tool} on PATH")
    make = shutil.which("make") or next(Path(os.environ.get("LOCALAPPDATA", "")).glob(
        "Microsoft/WinGet/Packages/ezwinports.make*/bin/make.exe"), None)
    out("PASS" if shutil.which("make") else "WARN",
        "make on PATH" if shutil.which("make") else
        f"make not on PATH ({make or 'not installed'}) - eval runs via tools/corpus/.venv python directly")
    venv = ROOT / "tools/corpus/.venv" / ("Scripts/python.exe" if WIN else "bin/python")
    out("PASS" if venv.exists() else "WARN", "eval venv (tools/corpus/.venv) present" if venv.exists()
        else "eval venv missing - `make venv`")
    if WIN:
        jbr = Path(r"C:\Program Files\Android\Android Studio\jbr")
        out("PASS" if jbr.exists() else "WARN", "Android Studio JBR (JDK for the Kotlin harness check)")
    cli = shutil.which("claude")
    if cli:
        v = subprocess.run("claude --version", shell=True, capture_output=True, text=True).stdout
        m = re.search(r"(\d+)\.(\d+)\.(\d+)", v)
        ver = tuple(map(int, m.groups())) if m else (0, 0, 0)
        out("PASS" if ver >= MIN_CLI else "WARN",
            f"terminal claude {'.'.join(map(str, ver))}" + ("" if ver >= MIN_CLI else
            f" < {'.'.join(map(str, MIN_CLI))} - update: npm install -g @anthropic-ai/claude-code@latest"))
    r = subprocess.run(["git", "check-ignore", "-q", ".claude/agents/adversarial-reviewer.md"], cwd=ROOT)
    out("PASS" if r.returncode == 1 else "FAIL", ".claude/agents is tracked by git (not ignored)")
    r = subprocess.run(["git", "check-ignore", "-q", ".claude/state/verify.json"], cwd=ROOT)
    out("PASS" if r.returncode == 0 else "FAIL", ".claude/state is ignored by git")


if __name__ == "__main__":
    for step in (check_agents, check_skills, check_settings, check_hooks_run, check_paths, check_tools):
        try:
            step()
        except Exception as e:
            out("FAIL", f"{step.__name__} crashed: {e}")
    print(f"health: {'OK' if not fails else f'{fails} FAIL'}")
    sys.exit(1 if fails else 0)
