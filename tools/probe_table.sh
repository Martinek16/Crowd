#!/usr/bin/env bash
# Row-per-log summary of the mic sweep: the columns the P2 decision needs.
# Usage: tools/probe_table.sh <log>...
set -uo pipefail

printf '%-16s %-5s %5s %5s %6s %6s  %5s %5s %5s %5s  %7s  %-9s %s\n' \
  signal arm lock% raw% comp% swaps g1 g2 g3 g4 hole cfn/cfo blocks

for f in "$@"; do
  name=$(basename "$f" .jsonl)
  sig=${name%%_*}
  arm=0
  case "$name" in *.w*) arm=${name##*.w} ;; esac
  base=${name%%.*}
  case "$base" in
    a3*) bpm=128 ;; b1*) bpm=128 ;; b3*) bpm=124 ;;
    c1*) bpm=140 ;; c2*) bpm=174 ;; *) bpm=120 ;;
  esac

  rep=$(dart run tools/analyze_probe.dart "$f" --bpm "$bpm" 2>/dev/null)

  lock=$(sed -n 's/.*clock state.*locked \([0-9]*\)%.*/\1/p' <<<"$rep")
  [ -n "$lock" ] || lock=0
  comp=$(sed -n 's/.*on the beat, comp\. *\([0-9.]*\) %.*/\1/p' <<<"$rep")
  raw=$(sed -n 's/.*on the beat, comp\..*(was \([0-9.]*\) %).*/\1/p' <<<"$rep")
  swaps=$(grep -c '"e":"swap"' "$f")
  g1=$(sed -n 's/^  1  beats *\([0-9.]*\) %.*/\1/p' <<<"$rep")
  g2=$(sed -n 's/^  2  beats *\([0-9.]*\) %.*/\1/p' <<<"$rep")
  g3=$(sed -n 's/^  3  beats *\([0-9.]*\) %.*/\1/p' <<<"$rep")
  g4=$(sed -n 's/^  4  beats *\([0-9.]*\) %.*/\1/p' <<<"$rep")
  # Two numbers: every hole, and every hole after the first 15 s. The cold
  # start is always the longest one and says nothing about the confirm window.
  hole=$(sed -n 's/.*at \([0-9]*\)s *\([0-9.]*\) beats.*/\1 \2/p' <<<"$rep" \
         | awk '{if($2>a)a=$2; if($1>=15&&$2>b)b=$2} END{printf "%.1f/%.1f", a+0, b+0}')
  st=$(grep '"e":"st"' "$f" | tail -1)
  cf=$(sed -n 's/.*"cfn":\([0-9]*\),"cfo":\([0-9]*\).*/\1\/\2/p' <<<"$st")
  blk=$(sed -n '/^WITHHELD SWAPS/,$p' <<<"$rep" | tail -n +2 \
        | awk 'NF>=3{printf "%s%s:%s", (n++?" ":""), $1, $2}')
  [ -n "$blk" ] || blk=none

  printf '%-16s %-5s %5s %5s %6s %6s  %5s %5s %5s %5s  %7s  %-9s %s\n' \
    "$base" "$arm" "$lock" "${raw:-?}" "${comp:-?}" "$swaps" \
    "${g1:-?}" "${g2:-0}" "${g3:-0}" "${g4:-0}" "$hole" "${cf:-?}" "$blk"
done
