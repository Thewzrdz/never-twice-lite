#!/usr/bin/env bash
# tests/run.sh: tests for the bash scripts, with a stand-in agent (no model is called).
# Usage: bash tests/run.sh. KIT=<folder> tests another copy of the kit (default: this repository).
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
KIT="${KIT:-$HERE}"
STUB="$HERE/tests/stub-agent.sh"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/ntl-tests-XXXXXX") || exit 1
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok() { echo "ok   $*"; PASS=$((PASS + 1)); }
bad() { echo "FAIL $*"; FAIL=$((FAIL + 1)); }
check() { if [ "$1" = 0 ]; then ok "$2"; else bad "$2"; fi; }
# new_brain NAME: a fresh copy of the kit's agents folder in $WORK/NAME
new_brain() { mkdir -p "$WORK/$1" && cp -R "$KIT/agents" "$WORK/$1/" && rm -rf "$WORK/$1/agents/logs"; printf '%s\n' "$WORK/$1"; }
has_esc() { LC_ALL=C grep -q "$(printf '\033')" "$1"; }

echo "Testing the kit in $KIT"

# 1. The demo, run end to end with the stand-in agent, ends PROOF: PASS
T="$WORK/tmp-demo"; mkdir -p "$T"
TMPDIR="$T" AGENT_CMD="bash '$STUB'" bash "$KIT/demo.sh" > "$WORK/demo.out" 2>&1
tail -n 1 "$WORK/demo.out" | grep -q '^PROOF: PASS'; check $? "demo.sh with a stand-in agent ends PROOF: PASS"

# 2. Finding A: the default demo folder is new, private and not a name another user can create first
T="$WORK/tmp-plant"; mkdir -p "$T"; : > "$WORK/planted"
NOW=$(date +%s)
for i in $(seq 0 40); do
  D=$(date -d "@$((NOW + i))" +%Y%m%d-%H%M%S 2>/dev/null || date -r "$((NOW + i))" +%Y%m%d-%H%M%S)
  mkdir -p "$T/never-twice-demo-$D"; echo "$T/never-twice-demo-$D" >> "$WORK/planted"
done
TMPDIR="$T" AGENT_CMD="bash '$STUB'" bash "$KIT/demo.sh" > "$WORK/demo-plant.out" 2>&1
USED=$(sed -n 's/^Demo folder: //p' "$WORK/demo-plant.out" | head -n 1)
if [ -n "$USED" ] && [ -d "$USED" ] && ! grep -qxF "$USED" "$WORK/planted"; then ok "demo.sh does not use a demo folder created before it ran"
else bad "demo.sh used a folder that existed before it ran: ${USED:-none}"; fi
if [ "$(uname -s | cut -c1-5)" = MINGW ] || [ "$(uname -s | cut -c1-4)" = MSYS ] || [ "$(uname -s | cut -c1-6)" = CYGWIN ]; then
  echo "skip demo folder mode check (Windows file system has no Unix modes)"
else
  MODE=$(stat -c %a "$USED" 2>/dev/null || stat -f %Lp "$USED" 2>/dev/null)
  [ "$MODE" = 700 ]; check $? "demo folder has mode 700 (got ${MODE:-none})"
fi

echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
