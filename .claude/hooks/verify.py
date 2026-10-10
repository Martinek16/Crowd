"""Crowd validation, scoped to what changed. The Stop gate (hooks.py) reads its stamp.

    python .claude/hooks/verify.py             # checks for the dirty working tree
    python .claude/hooks/verify.py --base main # also everything committed since main
    python .claude/hooks/verify.py --full      # full flutter test instead of the scoped set
    python .claude/hooks/verify.py --dry-run   # print the plan, run nothing, write no stamp

Result lines: PASS / FAIL / WARN / UNVERIFIED / REQUIRED. Exit 1 on any FAIL.
UNVERIFIED means this machine cannot check it (Swift on Windows, non-DSP Kotlin) —
report it, never call it verified. REQUIRED is a gate this script does not run
(the eval gate needs committed refs) — the owner's rules still demand it.
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # Windows pipes default to cp125x

ROOT = Path(__file__).resolve().parents[2]
STATE = ROOT / ".claude" / "state"
WIN = sys.platform == "win32"
JBR = Path(r"C:\Program Files\Android\Android Studio\jbr")

# Kotlin files the JVM eval harness compiles (tools/jvm-harness/build.gradle.kts).
HARNESS_KT = {"AudioReactivePlugin.kt", "WavFileSource.kt", "OctaveDemotion.kt", "AudioTrace.kt"}
# lib dir -> the suite that owns it ("touched suites green", CLAUDE.md DoD 2).
SUITES = {"lib/audio/": "test/audio", "lib/core/": "test/core",
          "lib/features/group_mode/": "test/features/group_mode",
          "lib/features/visualizer/": "test/features/visualizer",
          "lib/features/home/": "test/features/home",
          "lib/features/settings/": "test/features/settings"}
AUDIO_VISUAL = ("lib/audio/", "lib/features/visualizer/", "lib/core/show_log.dart",
                "android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt",
                "android/app/src/main/kotlin/com/crowd/lightshow/OctaveDemotion.kt",
                "ios/Runner/AudioReactivePlugin.swift")
SECRET = re.compile(r"eyJ[A-Za-z0-9_-]{20,}\.eyJ[A-Za-z0-9_-]{20,}|-----BEGIN [A-Z ]*PRIVATE KEY|"
                    r"\bsk-[A-Za-z0-9]{24,}|\bsbp_[A-Za-z0-9]{20,}")
PRINT = re.compile(r"(?<![\w.])print\(")
NEVER_COMMIT = re.compile(r"(^|/)(dart_defines/|\.env|key\.properties$|.*\.(jks|keystore|p12)$)")

results = []  # (level, message)


def add(level, msg):
    results.append((level, msg))
    print(f"{level:<10} {msg}", flush=True)


def sh(cmd, cwd=ROOT, env=None):
    if WIN and isinstance(cmd, list) and cmd and cmd[0] == "bash" and not shutil.which("bash"):
        git_bash = Path(r"C:\Program Files\Git\bin\bash.exe")
        if git_bash.exists():
            cmd = [str(git_bash), *cmd[1:]]
    r = subprocess.run(cmd, cwd=cwd, env=env, capture_output=True, text=True, encoding="utf-8",
                       errors="replace", shell=WIN and isinstance(cmd, str))
    return r.returncode, (r.stdout or "") + (r.stderr or "")


def git(*args):
    return sh(["git", *args])[1]


def changed(base):
    paths = set()
    out = git("status", "--porcelain", "-z", "--untracked-files=all").split("\0")
    i = 0
    while i < len(out):
        e = out[i]
        if len(e) > 3 and e[0] != "D" and e[1] != "D":
            paths.add(e[3:])
        if e[:1] in ("R", "C"):
            i += 1
        i += 1
    if base:
        paths |= set(git("diff", "--name-only", "--diff-filter=d", f"{base}...HEAD").split())
    # Substrings anywhere in the path; top-level output dirs by prefix only, so
    # `eval/` (results) is skipped but `tools/eval/` (code) is not.
    skip = ("/build/", ".dart_tool/", "__pycache__")
    top = ("build/", "eval/", "tools/results/")
    paths = (p.replace("\\", "/") for p in paths)
    return sorted(p for p in paths if not any(s in p for s in skip)
                  and not p.startswith(top) and (ROOT / p).is_file())


def added_lines(path, base):
    """Lines this change adds to `path` (whole file if untracked)."""
    tracked = sh(["git", "ls-files", "--error-unmatch", path])[0] == 0
    if not tracked:
        try:
            return (ROOT / path).read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            return []
    diff = git("diff", "-U0", base or "HEAD", "--", path)
    return [l[1:] for l in diff.splitlines() if l.startswith("+") and not l.startswith("+++")]


def hygiene(files, base):
    for p in files:
        if NEVER_COMMIT.search(p):
            add("FAIL", f"{p}: secrets/signing path must never be tracked")
            continue
        if (ROOT / p).stat().st_size > 5_000_000:
            add("WARN", f"{p}: > 5 MB — generated or binary file in the change?")
            continue
        if not p.endswith((".dart", ".kt", ".swift", ".py", ".sh", ".js", ".ts", ".sql", ".yaml",
                           ".yml", ".json", ".md", ".arb", ".gradle", ".kts", ".xml", ".plist")):
            continue
        lines = added_lines(p, base)
        for l in lines:
            if SECRET.search(l):
                add("FAIL", f"{p}: looks like a key/token in an added line")
                break
        if p.startswith("lib/") and p.endswith(".dart"):
            if any(PRINT.search(l) and not l.lstrip().startswith("//") for l in lines):
                add("FAIL", f"{p}: print() added — use AppLogger (CLAUDE.md UI conventions)")
            if p.startswith("lib/audio/") and any("DateTime.now()" in l for l in lines):
                add("WARN", f"{p}: DateTime.now() added in DSP code — time must be injected (nowMs)")
        n_todo = 0 if p.startswith(".claude/") else sum(
            1 for l in lines if re.search(r"\b(TODO|FIXME|XXX)\b", l))
        if n_todo:
            add("WARN", f"{p}: {n_todo} TODO/FIXME added — resolve or report it")
    if "docs/SPEC.md" in files:
        add("WARN", "docs/SPEC.md changed — only the owner edits SPEC (CLAUDE.md rule 6)")
    arb = [p for p in files if p.startswith("lib/l10n/") and p.endswith(".arb")]
    gen = [p for p in files if p.startswith("lib/l10n/app_localizations")]
    if arb and not gen:
        add("WARN", "ARB changed but generated l10n did not — run `flutter gen-l10n`")


def test_targets(files, full):
    if full:
        return ["test"]
    targets = set()
    for p in files:
        if p.startswith("test/") and p.endswith("_test.dart"):
            targets.add(p)
        for prefix, suite in SUITES.items():
            if p.startswith(prefix) and (ROOT / suite).is_dir():
                targets.add(suite)
    lib = [p for p in files if p.startswith("lib/") and p.endswith(".dart")]
    if lib:
        # Tests that import a changed lib file, wherever they live.
        names = [Path(p).name for p in lib]
        for t in (ROOT / "test").rglob("*_test.dart"):
            src = t.read_text(encoding="utf-8", errors="replace")
            if any(f"/{n}'" in src for n in names):
                targets.add(t.relative_to(ROOT).as_posix())
        covered_dirs = {t for t in targets if not t.endswith(".dart")}
        for p in lib:
            name = Path(p).name
            hit = any(p.startswith(pre) and SUITES[pre] in covered_dirs for pre in SUITES) or any(
                f"/{name}'" in (ROOT / t).read_text(encoding="utf-8", errors="replace")
                for t in targets if t.endswith(".dart"))
            if not hit:
                add("WARN", f"{p}: no test imports it and no suite owns it — coverage gap")
    # A directory target makes its files redundant.
    dirs = [t for t in targets if not t.endswith(".dart")]
    return sorted(t for t in targets if t in dirs or not any(t.startswith(d + "/") for d in dirs))


def run_tests(targets):
    # cmd.exe caps a command line at 8191 chars: run in chunks.
    chunk, chunks = [], []
    for t in targets:
        if sum(len(x) + 1 for x in chunk) + len(t) > 6000:
            chunks.append(chunk)
            chunk = []
        chunk.append(t)
    if chunk:
        chunks.append(chunk)
    for c in chunks:
        code, out = sh(" ".join(["flutter", "test", "--no-pub", *c]) if WIN else ["flutter", "test", "--no-pub", *c])
        tail = [l for l in out.splitlines() if l.strip()][-1:] or ["(no output)"]
        summary = re.sub(r"\x1b\[[0-9;]*m", "", tail[0]).strip()[-160:]
        label = ", ".join(c) if len(c) <= 3 else f"{len(c)} targets"
        add("PASS" if code == 0 else "FAIL", f"flutter test {label}: {summary}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--base")
    ap.add_argument("--full", action="store_true")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()

    started = time.time()
    files = changed(a.base)
    print(f"verify: {len(files)} changed file(s)" + (f" (+ committed since {a.base})" if a.base else ""))
    if not files and not a.full:
        add("PASS", "nothing changed")

    hygiene(files, a.base)
    dart = [p for p in files if p.endswith(".dart") or p in ("pubspec.yaml", "analysis_options.yaml")]
    targets = test_targets(files, a.full) if (dart or a.full) else []
    kt = [p for p in files if p.endswith(".kt")]
    swift = [p for p in files if p.endswith(".swift")]
    py = [p for p in files if p.endswith(".py")]
    shs = [p for p in files if p.endswith(".sh")]

    if a.dry_run:
        print("plan:", json.dumps({"analyze": bool(dart), "tests": targets, "kotlin": kt,
                                   "swift": swift, "python": py, "shell": shs}, indent=1))
        return 0

    if dart:
        code, out = sh("flutter analyze --no-pub" if WIN else ["flutter", "analyze", "--no-pub"])
        last = [l for l in out.splitlines() if l.strip()][-1:] or [""]
        add("PASS" if code == 0 else "FAIL", f"flutter analyze: {last[0].strip()}")
        if code != 0:
            print("\n".join(l for l in out.splitlines() if " - " in l)[:3000])
    if targets:
        run_tests(targets)

    harness = [p for p in kt if Path(p).name in HARNESS_KT]
    if harness:
        env = dict(os.environ)
        if WIN and JBR.exists() and "JAVA_HOME" not in env:
            env["JAVA_HOME"] = str(JBR)
        gradlew = str(ROOT / "android" / ("gradlew.bat" if WIN else "gradlew"))
        code, out = sh([gradlew, "-p", str(ROOT / "tools/jvm-harness"), "compileKotlin", "-q"], env=env)
        add("PASS" if code == 0 else "FAIL", f"kotlin compile (jvm-harness): {', '.join(harness)}")
        if code != 0:
            print("\n".join(l for l in out.splitlines() if l.startswith("e:"))[:3000])
    for p in kt:
        if p not in harness:
            add("UNVERIFIED", f"{p}: not in the JVM harness; compiles only in an app build (owner)")
    for p in swift:
        add("UNVERIFIED", f"{p}: Swift cannot be compiled on this machine — review by reading")

    for p in py:
        code, out = sh([sys.executable, "-m", "py_compile", p])
        add("PASS" if code == 0 else "FAIL", f"py_compile {p}")
    for p in shs:
        code, out = sh(["bash", "-n", p])
        add("PASS" if code == 0 else "FAIL", f"bash -n {p}" + ("" if code == 0 else f": {out.strip()[:200]}"))

    if any(p.startswith(AUDIO_VISUAL) for p in files):
        branch = git("branch", "--show-current").strip()
        add("REQUIRED", f"eval gate (CLAUDE.md): commit, then `make eval-compare BRANCH={branch}` "
                        "— total >= main, no track down > 2 points")

    failed = [m for lvl, m in results if lvl == "FAIL"]
    STATE.mkdir(parents=True, exist_ok=True)
    (STATE / "verify.json").write_text(json.dumps({
        "time": started, "ok": not failed, "failed": failed, "files": len(files),
        "unverified": [m for lvl, m in results if lvl == "UNVERIFIED"],
        "required": [m for lvl, m in results if lvl == "REQUIRED"],
        "full": a.full}, indent=1), encoding="utf-8")
    print(f"verify: {'FAIL' if failed else 'OK'} in {time.time() - started:.0f} s")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
