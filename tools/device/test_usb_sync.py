"""Unit tests for tools/device/usb_sync.py using a local mock HTTP server and fake ADB."""
from __future__ import annotations

import json
import shutil
import sys
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from subprocess import CompletedProcess

sys.path.insert(0, str(Path(__file__).resolve().parent))
import usb_sync  # noqa: E402


class FakePhoneAdb(usb_sync.AdbClient):
    """Fake AdbClient backed by a local directory representing /sdcard/.../files."""

    def __init__(self, phone_root: Path) -> None:
        self.phone_root = phone_root
        self.commands: list[list[str]] = []
        super().__init__(adb_path="adb", serial="FAKE123", runner=self._run_fake)

    def _map_remote(self, remote_path: str) -> Path:
        prefix = usb_sync.REMOTE_FILES_DIR
        if remote_path == prefix:
            return self.phone_root
        if not remote_path.startswith(prefix + "/"):
            raise AssertionError(f"Unexpected remote path: {remote_path}")
        rel = remote_path[len(prefix) + 1 :]
        return self.phone_root.joinpath(*rel.split("/"))

    def _run_fake(self, cmd: list[str], **_: object) -> CompletedProcess[str]:
        self.commands.append(cmd)
        # Strip ['adb', '-s', 'FAKE123']
        args = cmd[3:] if len(cmd) >= 3 and cmd[1] == "-s" else cmd[1:]
        op = args[0]
        if op == "push":
            src = Path(args[1])
            dst = self._map_remote(args[2])
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
            return CompletedProcess(cmd, 0, "", "")
        if op == "pull":
            src = self._map_remote(args[1])
            dst = Path(args[2])
            if dst.exists():
                shutil.rmtree(dst)
            shutil.copytree(src, dst)
            return CompletedProcess(cmd, 0, "", "")
        if op == "shell":
            sub = args[1]
            if sub == "test" and args[2] == "-d":
                p = self._map_remote(args[3])
                return CompletedProcess(cmd, 0 if p.is_dir() else 1, "", "")
            if sub == "mkdir" and args[2] == "-p":
                p = self._map_remote(args[3])
                p.mkdir(parents=True, exist_ok=True)
                return CompletedProcess(cmd, 0, "", "")
            if sub == "mv":
                src = self._map_remote(args[2])
                dst = self._map_remote(args[3])
                src.rename(dst)
                return CompletedProcess(cmd, 0, "", "")
            if sub == "rm" and args[2] == "-f":
                p = self._map_remote(args[3])
                p.unlink(missing_ok=True)
                return CompletedProcess(cmd, 0, "", "")
        return CompletedProcess(cmd, 1, "", f"Unsupported fake adb cmd: {cmd}")


class _MockSupabaseState:
    def __init__(self) -> None:
        self.requests: list[tuple[str, str, dict[str, str], bytes]] = []
        self.responses: dict[tuple[str, str], tuple[int, str]] = {}
        self.fail_on_path_contains: Optional[str] = None
        self.fail_status: int = 500


from typing import Optional  # noqa: E402


def _make_handler(state: _MockSupabaseState) -> type[BaseHTTPRequestHandler]:
    class Handler(BaseHTTPRequestHandler):
        def _handle(self, method: str) -> None:
            length = int(self.headers.get("Content-Length", "0") or "0")
            body = self.rfile.read(length) if length > 0 else b""
            headers = {k.lower(): v for k, v in self.headers.items()}
            state.requests.append((method, self.path, headers, body))

            if state.fail_on_path_contains and state.fail_on_path_contains in self.path:
                self.send_response(state.fail_status)
                self.end_headers()
                self.wfile.write(b'{"message":"simulated failure"}')
                return

            for (resp_method, key), (code, resp_body) in state.responses.items():
                if resp_method == method and self.path.startswith(key):
                    self.send_response(code)
                    self.end_headers()
                    self.wfile.write(resp_body.encode("utf-8"))
                    return

            self.send_response(201)
            self.end_headers()

        def do_POST(self) -> None:  # noqa: N802
            self._handle("POST")

        def do_PATCH(self) -> None:  # noqa: N802
            self._handle("PATCH")

        def log_message(self, format: str, *args: object) -> None:
            return

    return Handler


class UsbSyncTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="usb_sync_test_"))
        self.repo_root = self.tmp / "repo"
        self.phone_root = self.tmp / "phone_files"
        self.work_dir = self.tmp / "work"
        self.repo_root.mkdir()
        self.phone_root.mkdir()
        (self.repo_root / "tools" / "eval" / "config").mkdir(parents=True)
        (self.repo_root / "pubspec.yaml").write_text("name: crowd\nversion: 1.7.2+148\n", encoding="utf-8")
        (self.repo_root / "tools" / "eval" / "config" / "1.7.2.json").write_text(
            json.dumps(
                {
                    "merged": {
                        "se_fire_lead_ms": 70.0,
                        "bl_prefer_stride_2": 1,
                        "sync_click_devices": [],
                        "brand_enabled": False,
                    }
                }
            ),
            encoding="utf-8",
        )
        self.adb = FakePhoneAdb(self.phone_root)

        self.state = _MockSupabaseState()
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), _make_handler(self.state))
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        host, port = self.server.server_address
        self.client = usb_sync.SupabaseHttpClient(f"http://{host}:{port}", "anon-test-key")

    def tearDown(self) -> None:
        self.server.shutdown()
        self.server.server_close()
        shutil.rmtree(self.tmp, ignore_errors=True)

    def test_push_config_writes_numeric_flags_and_usb_switches(self) -> None:
        usb_sync.push_config(
            self.adb,
            root=self.repo_root,
            overrides=["se_fire_lead_ms=55"],
            refresh_from_server=False,
        )
        probe_text = (self.phone_root / "probe_on").read_text(encoding="utf-8")
        lines = dict(line.split("=", 1) for line in probe_text.strip().splitlines())
        self.assertEqual(lines["showlog_enabled"], "1")
        self.assertEqual(lines["showlog_keep_local"], "1")
        self.assertEqual(lines["outbox_keep_local"], "1")
        self.assertEqual(lines["se_fire_lead_ms"], "55")
        self.assertEqual(lines["brand_enabled"], "0")
        self.assertNotIn("sync_click_devices", lines)

    def test_pull_upload_replays_strict_order_and_handles_409_idempotently(self) -> None:
        # Prepare show_logs: one un-uploaded part and one already .uploaded
        s_dir = self.phone_root / "show_logs" / "20261121T200000_sess-1"
        s_dir.mkdir(parents=True)
        (s_dir / "part_0000.jsonl.gz.uploaded").write_bytes(b"already-done")
        (s_dir / "part_0001.jsonl.gz").write_bytes(b"gz-part-1")

        # Prepare outbox in strict sequence order
        ob_dir = self.phone_root / "supabase_outbox"
        ob_dir.mkdir(parents=True)
        writes = [
            (
                "000000000001__app_sessions_insert_sess-1.json",
                {"table": "app_sessions", "mode": "insert", "payload": {"session_id": "sess-1"}},
            ),
            (
                "000000000002__beta_dsp_log_sess-1.json",
                {
                    "table": "beta_dsp_log",
                    "mode": "upsert",
                    "onConflict": "session_id",
                    "payload": {"session_id": "sess-1"},
                },
            ),
            (
                "000000000003__show_logs_sess-1.json",
                {
                    "table": "show_logs",
                    "mode": "upsert",
                    "onConflict": "session_id",
                    "payload": {"session_id": "sess-1", "parts": 2},
                },
            ),
            (
                "000000000004__app_sessions_update_core_sess-1.json",
                {
                    "table": "app_sessions",
                    "mode": "update",
                    "eqColumn": "session_id",
                    "eqValue": "sess-1",
                    "payload": {"duration_s": 120},
                },
            ),
        ]
        for fname, obj in writes:
            (ob_dir / fname).write_text(json.dumps(obj), encoding="utf-8")

        # Simulate 409 already-exists on Storage and app_sessions insert
        self.state.responses[("POST", "/storage/v1/object/show-logs/")] = (
            400,
            '{"statusCode":"409","error":"Duplicate","message":"The resource already exists"}',
        )
        self.state.responses[("POST", "/rest/v1/app_sessions")] = (409, '{"code":"23505"}')

        summary = usb_sync.pull_upload(self.adb, self.client, work_dir=self.work_dir)
        self.assertEqual(summary.errors, [])
        self.assertEqual(summary.show_log_parts_uploaded, 1)
        self.assertEqual(summary.outbox_writes_uploaded, 4)
        self.assertEqual(summary.sessions, {"sess-1"})

        # Verify request order
        paths = [(m, p) for m, p, _, _ in self.state.requests]
        self.assertEqual(
            paths,
            [
                ("POST", "/storage/v1/object/show-logs/20261121T200000_sess-1/part_0001.jsonl.gz"),
                ("POST", "/rest/v1/app_sessions"),
                ("POST", "/rest/v1/beta_dsp_log?on_conflict=session_id"),
                ("POST", "/rest/v1/show_logs?on_conflict=session_id"),
                ("PATCH", "/rest/v1/app_sessions?session_id=eq.sess-1"),
            ],
        )

        # Phone part_0001 renamed to .uploaded; outbox cleared & backed up locally
        self.assertFalse((s_dir / "part_0001.jsonl.gz").exists())
        self.assertTrue((s_dir / "part_0001.jsonl.gz.uploaded").exists())
        self.assertEqual(list(ob_dir.iterdir()), [])
        self.assertEqual(len(list((self.work_dir / "uploaded_backup").glob("*.json"))), 4)

    def test_pull_upload_stops_on_error_and_preserves_remaining_phone_files(self) -> None:
        ob_dir = self.phone_root / "supabase_outbox"
        ob_dir.mkdir(parents=True)
        (ob_dir / "000000000001__a.json").write_text(
            json.dumps({"table": "app_sessions", "mode": "insert", "payload": {"session_id": "s1"}}),
            encoding="utf-8",
        )
        (ob_dir / "000000000002__b.json").write_text(
            json.dumps({"table": "beta_dsp_log", "mode": "upsert", "onConflict": "session_id", "payload": {"session_id": "s1"}}),
            encoding="utf-8",
        )
        (ob_dir / "000000000003__c.json").write_text(
            json.dumps({"table": "show_logs", "mode": "upsert", "onConflict": "session_id", "payload": {"session_id": "s1"}}),
            encoding="utf-8",
        )

        self.state.fail_on_path_contains = "beta_dsp_log"
        summary = usb_sync.pull_upload(self.adb, self.client, work_dir=self.work_dir)
        self.assertEqual(len(summary.errors), 1)
        self.assertEqual(summary.outbox_writes_uploaded, 1)
        # First succeeded and was deleted; 2nd and 3rd must still remain on phone!
        remaining = sorted(p.name for p in ob_dir.iterdir())
        self.assertEqual(remaining, ["000000000002__b.json", "000000000003__c.json"])

    def test_dry_run_makes_no_http_requests_or_device_deletes(self) -> None:
        s_dir = self.phone_root / "show_logs" / "20261121T200000_sess-2"
        s_dir.mkdir(parents=True)
        (s_dir / "part_0000.jsonl.gz").write_bytes(b"gz")
        ob_dir = self.phone_root / "supabase_outbox"
        ob_dir.mkdir(parents=True)
        (ob_dir / "000000000001__a.json").write_text(
            json.dumps({"table": "app_sessions", "mode": "insert", "payload": {"session_id": "sess-2"}}),
            encoding="utf-8",
        )

        summary = usb_sync.pull_upload(self.adb, self.client, work_dir=self.work_dir, dry_run=True)
        self.assertEqual(summary.errors, [])
        self.assertEqual(summary.show_log_parts_uploaded, 1)
        self.assertEqual(summary.outbox_writes_uploaded, 1)
        self.assertEqual(self.state.requests, [])
        self.assertTrue((s_dir / "part_0000.jsonl.gz").exists())
        self.assertTrue((ob_dir / "000000000001__a.json").exists())


if __name__ == "__main__":
    unittest.main()
