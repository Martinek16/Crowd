#!/usr/bin/env bash
#
# Build Crowd on a Mac and install it on a USB-connected iPhone, signed with a FREE Apple ID
# (issue-108). Steps for a person or an agent: BUILD_MAC.md.
#
# What it does: flutter pub get -> writes ios/Flutter/Signing.xcconfig (gitignored: your
# team, an entitlements file without Wi-Fi Aware, a bundle id unique to your team) ->
# pod install -> release build with dart_defines/prod.json -> install on the phone.
#
# Env overrides: TEAM=<10-char team id>  BUNDLE_ID=<id>  DEVICE=<udid>  FULL=1 (paid team:
# keep the full entitlements and com.crowd.lightshow)  CLEAN=0 (skip the clean start).
#
# Safe on an old clone after `git pull`: it starts clean (flutter clean + fresh Pods), so
# leftovers from earlier builds (stale Pods, Podfile.lock, Generated.xcconfig) cannot break it.
set -euo pipefail
cd "$(dirname "$0")/.."

die() { echo "ERROR: $*" >&2; exit 1; }

[ "$(uname)" = Darwin ] || die "run this on a Mac"
command -v flutter >/dev/null || die "flutter is not on PATH (needs Flutter 3.41.x)"
command -v xcodebuild >/dev/null || die "Xcode is not installed"
command -v pod >/dev/null || die "CocoaPods missing: brew install cocoapods"
[ -f dart_defines/prod.json ] || die "dart_defines/prod.json missing (it is in git; pull main)"

XCODE_MAJOR=$(xcodebuild -version | awk 'NR==1{split($2,v,"."); print v[1]}')
[ "${XCODE_MAJOR:-0}" -ge 26 ] || die "Xcode 26 or newer needed (iOS 26 SDK for Wi-Fi Aware types); found $(xcodebuild -version | head -1)"

# --- team ------------------------------------------------------------------------------
if [ -z "${TEAM:-}" ]; then
  TEAM=$(defaults export com.apple.dt.Xcode - 2>/dev/null | python3 -c '
import plistlib, sys
try:
    d = plistlib.loads(sys.stdin.buffer.read())
except Exception:
    sys.exit(0)
teams = [t for ts in d.get("IDEProvisioningTeamByIdentifier", {}).values() for t in ts]
teams.sort(key=lambda t: not t.get("isFreeProvisioningTeam", False))
print(teams[0]["teamID"] if teams else "")
' || true)
fi
[ -n "${TEAM:-}" ] || die "no Apple ID in Xcode. Open Xcode -> Settings -> Accounts -> + -> Apple ID, sign in, then rerun"
echo "team: $TEAM"

if [ "${FULL:-0}" = 1 ]; then
  ENT=Runner/Runner.entitlements
  BUNDLE_ID=${BUNDLE_ID:-com.crowd.lightshow}
else
  ENT=Runner/RunnerFree.entitlements
  # A free team cannot register an id someone else already owns, so make it ours.
  BUNDLE_ID=${BUNDLE_ID:-com.crowd.lightshow.$(echo "$TEAM" | tr 'A-Z' 'a-z')}
fi

if [ "${CLEAN:-1}" = 1 ]; then
  flutter clean
  rm -rf ios/Pods ios/Podfile.lock ios/.symlinks
fi
flutter pub get

cat > ios/Flutter/Signing.xcconfig <<XC
// Written by scripts/ios_mac_install.sh — local only, gitignored.
DEVELOPMENT_TEAM = $TEAM
CODE_SIGN_STYLE = Automatic
CROWD_ENTITLEMENTS = $ENT
CROWD_BUNDLE_ID = $BUNDLE_ID
XC
echo "bundle id: $BUNDLE_ID  entitlements: $ENT"

(cd ios && (pod install || pod install --repo-update))

# --- device ----------------------------------------------------------------------------
if [ -z "${DEVICE:-}" ]; then
  DEVICE=$(flutter devices --machine 2>/dev/null | python3 -c '
import json, sys
try:
    ds = json.load(sys.stdin)
except Exception:
    ds = []
ios = [d for d in ds if d.get("targetPlatform") == "ios" and not d.get("emulator")]
print(ios[0]["id"] if ios else "")
')
fi
[ -n "${DEVICE:-}" ] || die "no iPhone found. Plug it in by USB, unlock it, tap Trust, turn on Settings -> Privacy & Security -> Developer Mode, then rerun"
echo "device: $DEVICE"

SHA="$(git rev-parse --short HEAD)$(git diff --quiet || echo -dirty)"
# flutter adds -allowProvisioningUpdates, so Xcode creates the free certificate and profile.
flutter build ios --release \
  --dart-define-from-file=dart_defines/prod.json \
  --dart-define=GIT_SHA="$SHA"

APP=build/ios/iphoneos/Runner.app
[ -d "$APP" ] || die "build finished but $APP is missing"
if xcrun devicectl --version >/dev/null 2>&1; then
  xcrun devicectl device install app --device "$DEVICE" "$APP"
else
  flutter install --release -d "$DEVICE"
fi

cat <<MSG

Installed Crowd ($(grep '^version:' pubspec.yaml | awk '{print $2}'), $SHA) on the iPhone.
First time only: iPhone Settings -> General -> VPN & Device Management -> your Apple ID -> Trust.
A free-account install stops opening after 7 days: rerun this script to renew it.
MSG
