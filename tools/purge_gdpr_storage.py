#!/usr/bin/env python3
"""
Purges queued Storage objects for GDPR Art. 17 erasure (`gdpr_storage_purge_queue`).

Hosted Supabase Storage blocks direct SQL `DELETE FROM storage.objects`.
`delete_device_data()` records the erased device's `show-logs` object keys in
`public.gdpr_storage_purge_queue`; this script drains that queue through the
official Supabase Storage HTTP API (`DELETE /storage/v1/object/show-logs`).

Usage:
  python tools/purge_gdpr_storage.py
"""

from __future__ import annotations

import base64
import json
import os
import pathlib
import sys
import urllib.error
import urllib.parse
import urllib.request


def _load_env_local(root: pathlib.Path) -> dict[str, str]:
    out: dict[str, str] = {}
    env_path = root / '.env.local'
    if not env_path.exists():
        return out
    for raw in env_path.read_text(encoding='utf-8').splitlines():
        line = raw.strip()
        if not line or line.startswith('#') or '=' not in line:
            continue
        k, v = line.split('=', 1)
        out[k.strip()] = v.strip().strip('"').strip("'")
    return out


def _jwt_role(token: str) -> str:
    try:
        payload = token.split('.')[1]
        payload += '=' * (-len(payload) % 4)
        return str(json.loads(base64.urlsafe_b64decode(payload)).get('role', ''))
    except Exception:
        return ''


def _request(url: str, key: str, method: str, path: str, body: object = None) -> tuple[int, object]:
    headers = {
        'apikey': key,
        'Authorization': f'Bearer {key}',
        'Content-Type': 'application/json',
    }
    data = json.dumps(body).encode('utf-8') if body is not None else None
    req = urllib.request.Request(url + path, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            raw = resp.read().decode('utf-8')
            return resp.status, (json.loads(raw) if raw else None)
    except urllib.error.HTTPError as e:
        raw = e.read().decode('utf-8', errors='ignore')
        return e.code, raw[:300]


def main() -> int:
    root = pathlib.Path(__file__).resolve().parent.parent
    prod_json = json.loads((root / 'dart_defines' / 'prod.json').read_text(encoding='utf-8'))
    url = str(prod_json['SUPABASE_URL']).rstrip('/')

    env_local = _load_env_local(root)
    key = (
        os.environ.get('SUPABASE_SERVICE_ROLE_KEY')
        or env_local.get('SUPABASE_SERVICE_ROLE_KEY_PROD')
        or env_local.get('SUPABASE_SERVICE_ROLE_KEY')
        or ''
    ).strip()
    if _jwt_role(key) != 'service_role':
        print('ERROR: SUPABASE_SERVICE_ROLE_KEY (role=service_role) is required.', file=sys.stderr)
        return 1

    total_purged = 0
    while True:
        st, rows = _request(url, key, 'GET', '/rest/v1/gdpr_storage_purge_queue?select=object_name&limit=100')
        if st != 200 or not isinstance(rows, list):
            print(f'ERROR fetching purge queue: HTTP {st} {rows}', file=sys.stderr)
            return 1
        names = [str(r['object_name']) for r in rows if r.get('object_name')]
        if not names:
            break

        st_del, res_del = _request(url, key, 'DELETE', '/storage/v1/object/show-logs', {'prefixes': names})
        if st_del not in (200, 204):
            print(f'ERROR deleting Storage objects: HTTP {st_del} {res_del}', file=sys.stderr)
            return 1

        # Remove acknowledged object names from queue using safe double-quoted PostgREST in.(...)
        quoted = ','.join('"' + n.replace('"', '""') + '"' for n in names)
        flt = urllib.parse.quote(f'in.({quoted})', safe='(),"%')
        st_q, res_q = _request(url, key, 'DELETE', f'/rest/v1/gdpr_storage_purge_queue?object_name={flt}')
        if st_q not in (200, 204):
            print(f'ERROR clearing purge queue rows: HTTP {st_q} {res_q}', file=sys.stderr)
            return 1

        total_purged += len(names)
        if len(names) < 100:
            break

    print(f'Purged {total_purged} GDPR Storage object(s).')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
