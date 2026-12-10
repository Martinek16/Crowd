#!/usr/bin/env bash
#
# The only supported way to build a release APK.
#
# GIT_SHA is the ONLY identifier that changes whenever the code does:
# app_version + app_build identify a RELEASE, not a BINARY, and on 2026-09-13
# two different binaries both shipped as 1.6.1+43. On 2026-09-20 an 81-minute
# field session logged `sha: nosha` and nothing could say which code had
# produced it — an arm was lost to a build command typed by hand.
#
# The dirty marker is not optional. A bare SHA taken from a tree with
# uncommitted changes describes something that is not in the binary, which is
# worse than no SHA at all: it looks like an identifier and is not one.
set -euo pipefail
cd "$(dirname "$0")/.."

SHA="$(git rev-parse --short HEAD)$(git diff --quiet || echo -dirty)"

if [ -z "$SHA" ] || [ "$SHA" = "-dirty" ]; then
  echo "refusing to build: git rev-parse produced no SHA" >&2
  exit 1
fi

case "$SHA" in
  *-dirty)
    echo "WARNING: building from a DIRTY tree — the binary contains changes" >&2
    echo "         that are in no commit. Telemetry will read '$SHA'." >&2
    ;;
esac

# Without SENTRY_DSN, CrashReporter never starts in release: crashes and ANRs
# stay invisible. Loud, not fatal — a field-test APK may still be wanted.
if ! grep -Eq '"SENTRY_DSN"[[:space:]]*:[[:space:]]*"https://' dart_defines/prod.json; then
  echo "WARNING: dart_defines/prod.json has no SENTRY_DSN — crash reporting" >&2
  echo "         is OFF in this build (Sentry: Project Settings > Client Keys)." >&2
fi

echo "building with GIT_SHA=$SHA"
exec flutter build apk --release \
  --dart-define-from-file=dart_defines/prod.json \
  --dart-define=GIT_SHA="$SHA" \
  "$@"
