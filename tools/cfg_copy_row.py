"""Copy a dsp_version_config row onto a new app_version (stdin -> stdout).

Used by `tools/cfg_write.sh release`. Kept as a file rather than a heredoc so
the shell script stays readable and this stays testable.
"""
import json
import sys

rows = json.load(sys.stdin)
if not rows:
    sys.exit('no dsp_version_config row to copy from')

row = dict(rows[0])
src = row.get('app_version')
# Identity and bookkeeping belong to the new row, not to the one copied.
for key in ('id', 'first_seen_at', 'updated_at', 'created_at'):
    row.pop(key, None)
row['app_version'] = sys.argv[1]
note = (row.get('notes') or '').strip()
row['notes'] = f'copied from {src} at release. {note}'.strip()
json.dump(row, sys.stdout)
