#!/usr/bin/env bash
#
# Creates a git worktree that can actually build.
#
# `git worktree add` alone gives you a tree that compiles and tests fine and
# then fails at `scripts/build_apk.sh` with
#
#   Did not find the file passed to "--dart-define-from-file". Path: dart_defines/prod.json
#
# because dart_defines/ is gitignored (it holds the Supabase keys) and a new
# worktree only gets what git tracks. Found the hard way on 2026-09-28, after a
# 90-second Gradle run that produced nothing.
#
#   scripts/new_worktree.sh ../crowd_merge feat/ui-redesign-plus-audio [start-point]
#
# With a start-point the branch is created there; without one the branch must
# already exist. The same branch cannot be checked out in two worktrees.
set -euo pipefail
cd "$(dirname "$0")/.."

path=${1:?usage: new_worktree.sh <path> <branch> [start-point]}
branch=${2:?usage: new_worktree.sh <path> <branch> [start-point]}
start=${3:-}

if [ -e "$path" ]; then
  echo "refusing: $path already exists" >&2
  exit 1
fi

if [ -n "$start" ]; then
  git worktree add -b "$branch" "$path" "$start"
else
  git worktree add "$path" "$branch"
fi

# The untracked files a build needs. dart_defines is the one that breaks the
# build; the rest are conveniences, so a missing one is a note, not a failure.
for item in dart_defines; do
  if [ -e "$item" ]; then
    cp -r "$item" "$path/"
    echo "copied $item"
  else
    echo "WARNING: $item is missing here too — the new worktree will not build" >&2
  fi
done
# The Gradle wrapper and the SDK path are gitignored too; without them the eval's
# jvm-harness build fails ("gradlew.bat is not recognized", 2026-10-03).
for item in android/gradlew android/gradlew.bat android/gradle/wrapper/gradle-wrapper.jar             android/local.properties; do
  if [ -e "$item" ]; then
    mkdir -p "$path/$(dirname "$item")" && cp "$item" "$path/$item" && echo "copied $item"
  else
    echo "note: $item is missing here — eval's jvm-harness will not build" >&2
  fi
done

echo
echo "worktree ready: $path ($branch)"
echo "  cd $path && flutter test && bash scripts/build_apk.sh"
