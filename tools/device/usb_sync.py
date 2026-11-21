"""USB device config push & offline Supabase sync for Android test phones.

Supports devices without Wi-Fi (e.g. broken Wi-Fi chip) using ADB over USB:
  python tools/device/usb_sync.py push-config [--serial <id>] [--set k=v ...]
  python tools/device/usb_sync.py pull-upload [--serial <id>] [--dry-run] [--work-dir <dir>]
"""
from __future__ import annotations

import argparse
import json
import os
import posixpath
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable, Iterable, Mapping, Optional, Sequence

ROOT = Path(__file__).resolve().parents[2]
PKG = "com.crowd.lightshow"
REMOTE_FILES_DIR = f"/sdcard/Android/data/{PKG}/files"
REMOTE_PROBE_ON = f"{REMOTE_FILES_DIR}/probe_on"
REMOTE_SHOW_LOGS = f"{REMOTE_FILES_DIR}/show_logs"
REMOTE_OUTBOX = f"{REMOTE_FILES_DIR}/supabase_outbox"

DEFAULT_WORK_DIR = ROOT / "scratch" / "usb_sync"


def find_adb() -> str:
    """Locate adb on PATH or standard Android SDK locations."""
    found = shutil.which("adb")
    if found:
        return found

    candidates: list[Path] = []
    for env_key in ("ANDROID_HOME", "ANDROID_SDK_ROOT"):
        val = os.environ.get(env_key)
        if val:
            candidates.append(Path(val) / "platform-tools" / "adb.exe")
            candidates.append(Path(val) / "platform-tools" / "adb")

    local_appdata = os.environ.get("LOCALAPPDATA")
    if local_appdata:
        candidates.append(Path(local_appdata) / "Android" / "Sdk" / "platform-tools" / "adb.exe")

    candidates.append(Path.home() / "AppData" / "Local" / "Android" / "Sdk" / "platform-tools" / "adb.exe")

    for c in candidates:
        if c.is_file():
            return str(c)

    raise FileNotFoundError(
        "adb not found on PATH or in Android SDK platform-tools "
        "(set ANDROID_HOME or add platform-tools to PATH)"
    )


def parse_pubspec_version(pubspec_path: Optional[Path] = None) -> str:
    """Read semantic app version (without +build) from pubspec.yaml."""
    path = pubspec_path or (ROOT / "pubspec.yaml")
    text = path.read_text(encoding="utf-8")
    match = re.search(r"(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)", text)
    if not match:
        raise ValueError(f"Could not find semantic version in {path}")
    return match.group(1)


def load_prod_credentials(prod_json_path: Optional[Path] = None) -> tuple[str, str]:
    """Read (SUPABASE_URL, SUPABASE_KEY) from dart_defines/prod.json."""
    path = prod_json_path or (ROOT / "dart_defines" / "prod.json")
    data = json.loads(path.read_text(encoding="utf-8"))
    url = str(data.get("SUPABASE_URL") or "").rstrip("/")
    key = str(data.get("SUPABASE_KEY") or "").strip()
    if not url or not key:
        raise ValueError(f"Missing SUPABASE_URL or SUPABASE_KEY in {path}")
    return url, key


def build_probe_lines(
    merged: Mapping[str, object],
    overrides: Optional[Sequence[str]] = None,
) -> list[str]:
    """Format numeric/bool DSP parameters + USB test flags into probe_on lines."""
    params: dict[str, object] = {}
    for k, v in merged.items():
        if isinstance(v, bool):
            params[k] = 1 if v else 0
        elif isinstance(v, (int, float)):
            params[k] = v

    params["showlog_enabled"] = 1
    params["showlog_keep_local"] = 1
    params["outbox_keep_local"] = 1

    for raw in overrides or ():
        if "=" not in raw:
            raise ValueError(f"Invalid --set override {raw!r}; expected key=value")
        k, v_str = raw.split("=", 1)
        k = k.strip()
        v_str = v_str.strip()
        if not k:
            raise ValueError(f"Empty key in override {raw!r}")
        try:
            v_num = float(v_str)
        except ValueError as exc:
            raise ValueError(f"Override {k}={v_str!r} must be numeric") from exc
        params[k] = int(v_num) if v_num.is_integer() and "." not in v_str else v_num

    lines: list[str] = []
    for k in sorted(params):
        v = params[k]
        if isinstance(v, bool):
            v_out = "1" if v else "0"
        elif isinstance(v, int):
            v_out = str(v)
        else:
            v_out = str(v)
        lines.append(f"{k}={v_out}")
    return lines


def load_dsp_config_for_version(
    version: str,
    *,
    root: Path = ROOT,
    refresh_from_server: bool = True,
) -> dict[str, object]:
    """Fetch live dsp_config via pull_config.py or fall back to local snapshot."""
    cfg_path = root / "tools" / "eval" / "config" / f"{version}.json"
    if refresh_from_server:
        pull_script = root / "tools" / "eval" / "pull_config.py"
        if pull_script.is_file():
            proc = subprocess.run(
                [sys.executable, str(pull_script), version],
                cwd=root,
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
            )
            if proc.returncode != 0:
                print(
                    f"WARNING: pull_config.py failed ({proc.stderr.strip() or proc.stdout.strip()}); "
                    f"falling back to local snapshot {cfg_path}",
                    file=sys.stderr,
                )

    if not cfg_path.is_file():
        raise FileNotFoundError(f"Config snapshot not found: {cfg_path}")

    data = json.loads(cfg_path.read_text(encoding="utf-8"))
    merged = data.get("merged")
    if not isinstance(merged, dict):
        raise ValueError(f"Invalid config snapshot in {cfg_path}: missing 'merged' object")
    return merged


@dataclass
class AdbClient:
    """Thin wrapper around adb invocations for testability."""

    adb_path: str
    serial: Optional[str] = None
    runner: Callable[..., subprocess.CompletedProcess[str]] = subprocess.run

    def run(self, args: Sequence[str], *, check: bool = True) -> subprocess.CompletedProcess[str]:
        cmd = [self.adb_path]
        if self.serial:
            cmd.extend(["-s", self.serial])
        cmd.extend(args)
        proc = self.runner(
            cmd,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
        )
        if check and proc.returncode != 0:
            detail = (proc.stderr or proc.stdout or "").strip()
            raise RuntimeError(f"adb {' '.join(args)} failed (exit {proc.returncode}): {detail}")
        return proc

    def remote_dir_exists(self, remote_dir: str) -> bool:
        proc = self.run(["shell", "test", "-d", remote_dir], check=False)
        return proc.returncode == 0

    def mkdir_p(self, remote_dir: str) -> None:
        self.run(["shell", "mkdir", "-p", remote_dir])

    def push(self, local_path: Path, remote_path: str) -> None:
        self.run(["push", str(local_path), remote_path])

    def pull_dir(self, remote_dir: str, local_dir: Path) -> None:
        if local_dir.exists():
            shutil.rmtree(local_dir)
        local_dir.parent.mkdir(parents=True, exist_ok=True)
        self.run(["pull", remote_dir, str(local_dir)])

    def rename(self, remote_src: str, remote_dst: str) -> None:
        self.run(["shell", "mv", remote_src, remote_dst])

    def remove(self, remote_path: str) -> None:
        self.run(["shell", "rm", "-f", remote_path])


@dataclass
class SyncSummary:
    sessions: set[str] = field(default_factory=set)
    show_log_parts_uploaded: int = 0
    outbox_writes_uploaded: int = 0
    errors: list[str] = field(default_factory=list)


class SupabaseHttpClient:
    """Minimal PostgREST + Storage uploader using the app's anon credentials."""

    def __init__(self, base_url: str, anon_key: str, *, timeout: int = 30) -> None:
        self.base_url = base_url.rstrip("/")
        self.anon_key = anon_key
        self.timeout = timeout

    def _headers(self, extra: Optional[Mapping[str, str]] = None) -> dict[str, str]:
        headers = {
            "apikey": self.anon_key,
            "Authorization": f"Bearer {self.anon_key}",
        }
        if extra:
            headers.update(extra)
        return headers

    def _request(
        self,
        method: str,
        url: str,
        *,
        data: Optional[bytes] = None,
        headers: Optional[Mapping[str, str]] = None,
    ) -> tuple[int, str]:
        req = urllib.request.Request(
            url,
            data=data,
            headers=self._headers(headers),
            method=method,
        )
        try:
            with urllib.request.urlopen(req, timeout=self.timeout) as resp:
                body = resp.read().decode("utf-8", errors="replace")
                return resp.status, body
        except urllib.error.HTTPError as err:
            body = err.read().decode("utf-8", errors="replace")
            return err.code, body

    def upload_show_log_part(self, storage_object_name: str, gz_bytes: bytes) -> None:
        encoded_path = "/".join(
            urllib.parse.quote(seg, safe="")
            for seg in storage_object_name.split("/")
            if seg
        )
        url = f"{self.base_url}/storage/v1/object/show-logs/{encoded_path}"
        status, body = self._request(
            "POST",
            url,
            data=gz_bytes,
            headers={
                "Content-Type": "application/gzip",
                "x-upsert": "false",
            },
        )
        if status in (200, 201, 409):
            return
        lower = body.lower()
        if status == 400 and (
            "already exists" in lower or "duplicate" in lower or '"409"' in body
        ):
            return
        raise RuntimeError(f"Storage upload failed ({status}): {body}")

    def replay_pending_write(self, write: Mapping[str, object]) -> None:
        table = str(write["table"])
        mode = str(write["mode"])
        payload = write["payload"]
        raw_json = json.dumps(payload).encode("utf-8")
        table_q = urllib.parse.quote(table, safe="")

        if mode == "insert":
            url = f"{self.base_url}/rest/v1/{table_q}"
            status, body = self._request(
                "POST",
                url,
                data=raw_json,
                headers={
                    "Content-Type": "application/json",
                    "Prefer": "return=minimal",
                },
            )
            if 200 <= status < 300 or status == 409:
                return
            if "23505" in body or "duplicate key" in body.lower():
                return
            raise RuntimeError(f"PostgREST insert {table} failed ({status}): {body}")

        if mode == "upsert":
            url = f"{self.base_url}/rest/v1/{table_q}"
            on_conflict = write.get("onConflict")
            if isinstance(on_conflict, str) and on_conflict:
                url += f"?on_conflict={urllib.parse.quote(on_conflict, safe=',')}"
            status, body = self._request(
                "POST",
                url,
                data=raw_json,
                headers={
                    "Content-Type": "application/json",
                    "Prefer": "resolution=merge-duplicates,return=minimal",
                },
            )
            if 200 <= status < 300:
                return
            raise RuntimeError(f"PostgREST upsert {table} failed ({status}): {body}")

        if mode == "update":
            eq_col = write.get("eqColumn")
            eq_val = write.get("eqValue")
            if not eq_col or eq_val is None:
                raise ValueError(f"PendingWrite update missing eqColumn/eqValue: {write}")
            col_q = urllib.parse.quote(str(eq_col), safe="")
            val_q = urllib.parse.quote(str(eq_val), safe="")
            url = f"{self.base_url}/rest/v1/{table_q}?{col_q}=eq.{val_q}"
            status, body = self._request(
                "PATCH",
                url,
                data=raw_json,
                headers={
                    "Content-Type": "application/json",
                    "Prefer": "return=minimal",
                },
            )
            if 200 <= status < 300:
                return
            raise RuntimeError(f"PostgREST update {table} failed ({status}): {body}")

        raise ValueError(f"Unsupported PendingWrite mode: {mode!r}")


def push_config(
    adb: AdbClient,
    *,
    root: Path = ROOT,
    overrides: Optional[Sequence[str]] = None,
    refresh_from_server: bool = True,
) -> Path:
    """Write probe_on with current DSP config + local USB sync flags onto phone."""
    version = parse_pubspec_version(root / "pubspec.yaml")
    merged = load_dsp_config_for_version(
        version,
        root=root,
        refresh_from_server=refresh_from_server,
    )
    lines = build_probe_lines(merged, overrides=overrides)
    content = "\n".join(lines) + "\n"

    with tempfile.NamedTemporaryFile(
        mode="w",
        encoding="utf-8",
        newline="\n",
        suffix="_probe_on",
        delete=False,
    ) as tmp:
        tmp.write(content)
        tmp_path = Path(tmp.name)

    try:
        adb.mkdir_p(REMOTE_FILES_DIR)
        adb.push(tmp_path, REMOTE_PROBE_ON)
    finally:
        tmp_path.unlink(missing_ok=True)

    print(
        f"Pushed {len(lines)} keys (version {version}) to {REMOTE_PROBE_ON} "
        "(showlog_enabled=1, showlog_keep_local=1, outbox_keep_local=1)"
    )
    return Path(REMOTE_PROBE_ON)


def _session_id_from_prefix(prefix: str) -> str:
    # Format: YYYYMMDDTHHMMSS_<uuid> -> extract <uuid> when present.
    parts = prefix.split("_", 1)
    return parts[1] if len(parts) == 2 and parts[1] else prefix


def _session_id_from_write(write: Mapping[str, object]) -> Optional[str]:
    payload = write.get("payload")
    if isinstance(payload, Mapping) and payload.get("session_id"):
        return str(payload["session_id"])
    if write.get("eqColumn") == "session_id" and write.get("eqValue"):
        return str(write["eqValue"])
    return None


def _is_part_file(path: Path) -> bool:
    return path.is_file() and path.name.startswith("part_") and path.name.endswith(".jsonl.gz")


def pull_upload(
    adb: AdbClient,
    client: SupabaseHttpClient,
    *,
    work_dir: Path = DEFAULT_WORK_DIR,
    dry_run: bool = False,
) -> SyncSummary:
    """Pull show_logs + supabase_outbox from device and upload them in order."""
    summary = SyncSummary()
    show_logs_local = work_dir / "show_logs"
    outbox_local = work_dir / "supabase_outbox"
    backup_dir = work_dir / "uploaded_backup"

    # Phase 1: show_logs/*.jsonl.gz -> Storage bucket `show-logs`
    if adb.remote_dir_exists(REMOTE_SHOW_LOGS):
        adb.pull_dir(REMOTE_SHOW_LOGS, show_logs_local)
        if show_logs_local.is_dir():
            session_dirs = sorted(
                (d for d in show_logs_local.iterdir() if d.is_dir()),
                key=lambda p: p.name,
            )
            aborted = False
            for sdir in session_dirs:
                parts = sorted(
                    (f for f in sdir.iterdir() if _is_part_file(f)),
                    key=lambda p: p.name,
                )
                for part in parts:
                    obj_name = f"{sdir.name}/{part.name}"
                    summary.sessions.add(_session_id_from_prefix(sdir.name))
                    if dry_run:
                        print(f"[dry-run] show-logs upload: {obj_name}")
                        summary.show_log_parts_uploaded += 1
                        continue
                    try:
                        client.upload_show_log_part(obj_name, part.read_bytes())
                        remote_part = posixpath.join(REMOTE_SHOW_LOGS, sdir.name, part.name)
                        adb.rename(remote_part, f"{remote_part}.uploaded")
                        summary.show_log_parts_uploaded += 1
                    except Exception as exc:
                        summary.errors.append(f"show_logs {obj_name}: {exc}")
                        aborted = True
                        break
                if aborted:
                    break
            if aborted:
                return summary

    # Phase 2: supabase_outbox/*.json -> PostgREST in strict seq order
    if adb.remote_dir_exists(REMOTE_OUTBOX):
        adb.pull_dir(REMOTE_OUTBOX, outbox_local)
        if outbox_local.is_dir():
            files = sorted(
                (f for f in outbox_local.iterdir() if f.is_file() and f.name.endswith(".json")),
                key=lambda p: p.name,
            )
            if files and not dry_run:
                backup_dir.mkdir(parents=True, exist_ok=True)
            for f in files:
                try:
                    write = json.loads(f.read_text(encoding="utf-8"))
                except Exception as exc:
                    summary.errors.append(f"outbox parse {f.name}: {exc}")
                    break

                sid = _session_id_from_write(write)
                if sid:
                    summary.sessions.add(sid)

                if dry_run:
                    print(
                        f"[dry-run] outbox {write.get('mode')} -> "
                        f"{write.get('table')} ({f.name})"
                    )
                    summary.outbox_writes_uploaded += 1
                    continue

                try:
                    client.replay_pending_write(write)
                    shutil.copy2(f, backup_dir / f.name)
                    adb.remove(posixpath.join(REMOTE_OUTBOX, f.name))
                    summary.outbox_writes_uploaded += 1
                except Exception as exc:
                    summary.errors.append(f"outbox {f.name}: {exc}")
                    break

    return summary


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="Push DSP/test config and pull-upload offline Supabase data over USB ADB."
    )
    sub = parser.add_subparsers(dest="command", required=True)

    p_push = sub.add_parser("push-config", help="Push dsp_config + USB logging flags to probe_on")
    p_push.add_argument("--serial", help="ADB device serial")
    p_push.add_argument(
        "--set",
        dest="overrides",
        action="append",
        default=[],
        help="Override numeric key=value in probe_on (repeatable)",
    )
    p_push.add_argument(
        "--no-refresh",
        action="store_true",
        help="Skip live pull_config.py refresh and use local snapshot",
    )

    p_pull = sub.add_parser("pull-upload", help="Pull show_logs + supabase_outbox via ADB and upload")
    p_pull.add_argument("--serial", help="ADB device serial")
    p_pull.add_argument("--dry-run", action="store_true", help="Inspect without uploading or mutating device")
    p_pull.add_argument(
        "--work-dir",
        type=Path,
        default=DEFAULT_WORK_DIR,
        help="Local staging/backup directory",
    )

    args = parser.parse_args(argv)
    adb = AdbClient(find_adb(), serial=args.serial)

    if args.command == "push-config":
        push_config(
            adb,
            overrides=args.overrides,
            refresh_from_server=not args.no_refresh,
        )
        return 0

    url, key = load_prod_credentials()
    client = SupabaseHttpClient(url, key)
    summary = pull_upload(
        adb,
        client,
        work_dir=args.work_dir,
        dry_run=args.dry_run,
    )
    prefix = "[dry-run] " if args.dry_run else ""
    print(
        f"{prefix}USB sync summary: sessions={len(summary.sessions)}, "
        f"show_log_parts={summary.show_log_parts_uploaded}, "
        f"outbox_writes={summary.outbox_writes_uploaded}, "
        f"errors={len(summary.errors)}"
    )
    for err in summary.errors:
        print(f"ERROR: {err}", file=sys.stderr)
    return 1 if summary.errors else 0


if __name__ == "__main__":
    raise SystemExit(main())
