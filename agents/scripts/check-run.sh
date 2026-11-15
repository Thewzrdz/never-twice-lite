#!/usr/bin/env bash
# check-run.sh: mechanical checks around one agent run. run-job.sh calls it; you can too.
#   check-run.sh snapshot <dir>   record LESSONS.md before the run
#   check-run.sh verify <dir>     compare LESSONS.md with the snapshot, print one line per failure, exit 1 on any
# Checks: LESSONS.md is append-only, and every new entry has the right format.
# Optional env: BRAIN (folder that holds agents/, default: the folder this script is in).
set -u
BRAIN="${BRAIN:-$(cd "$(dirname "$0")/../.." && pwd)}"
A="$BRAIN/agents"
[ $# -eq 2 ] || { echo "usage: check-run.sh snapshot|verify <dir>" >&2; exit 2; }
MODE="$1"; SNAP="$2"

if [ "$MODE" = snapshot ]; then
  mkdir -p "$SNAP" || exit 1
  cp "$A/LESSONS.md" "$SNAP/lessons.before" 2>/dev/null || : > "$SNAP/lessons.before"
  exit 0
fi
[ "$MODE" = verify ] || { echo "usage: check-run.sh snapshot|verify <dir>" >&2; exit 2; }
[ -f "$SNAP/lessons.before" ] || { echo "FAIL no snapshot in $SNAP" ; exit 1; }

FAILS=0
fail() { echo "FAIL $*"; FAILS=$((FAILS + 1)); }

# 1. LESSONS.md is append-only, and 2. every new entry has the right format
SIZE=$(wc -c < "$SNAP/lessons.before" | tr -d ' ')
NEWCOUNT=0
if ! head -c "$SIZE" "$A/LESSONS.md" 2>/dev/null | cmp -s - "$SNAP/lessons.before"; then
  fail "LESSONS.md is append-only, but existing text was changed or removed"
else
  tail -c +"$((SIZE + 1))" "$A/LESSONS.md" > "$SNAP/lessons.new"
  NEWCOUNT=$(grep -c '^## ' "$SNAP/lessons.new" || true)
  BAD=$(LESSONS_FILE="$SNAP/lessons.new" bash "$A/scripts/lessons.sh" check)
  [ -z "$BAD" ] || echo "$BAD" | while IFS= read -r L; do echo "FAIL new lesson: $L"; done
  [ -z "$BAD" ] || FAILS=$((FAILS + 1))
fi

if [ "$FAILS" -gt 0 ]; then exit 1; fi
echo "PASS check-run: $NEWCOUNT lesson(s) added"
exit 0
