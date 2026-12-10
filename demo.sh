#!/usr/bin/env bash
# usage: demo.sh [--control] [--dir PATH] [--model MODEL] [--agent auto|hermes|claude] [--profile HERMES_PROFILE]
# Short proof (usually a few minutes) that the lessons loop works, in a separate demo folder (never your own project).
#   Run 1: an agent writes a product blurb. A house rule it was never told about says prices are written as
#          "USD 48". A check in this script (not the model) rejects the work, and a lesson is added with lessons.sh.
#   Run 2: a new session gets a similar task. The wrapper puts the lesson into the prompt.
#          The output is checked by the same function.
#   --control: run only the second task in a fresh folder with no lesson, to show the mistake recurs.
# Uses Hermes Agent or Claude Code and your model (AGENT setting, or AGENT_CMD, see the README). Each run has a 240 second hard timeout (the wrapper kills the run).
set -u
KIT=$(cd "$(dirname "$0")" && pwd)
CONTROL=0; DIR=""; MODEL_ARG=""; AGENT_ARG=""; PROFILE_ARG=""
while [ $# -gt 0 ]; do
  case "$1" in
    --control) CONTROL=1; shift ;;
    --dir) DIR="${2:-}"; shift 2 ;;
    --model) MODEL_ARG="${2:-}"; shift 2 ;;
    --agent) AGENT_ARG="${2:-}"; shift 2 ;;
    --profile) PROFILE_ARG="${2:-}"; shift 2 ;;
    -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
[ -n "$AGENT_ARG" ] && export AGENT="$AGENT_ARG"
[ -n "$PROFILE_ARG" ] && export HERMES_PROFILE="$PROFILE_ARG"
# which agent: the same rule run-job.sh uses (environment, then never-twice.conf, then auto)
A="${AGENT:-$(sed -n 's/^AGENT=//p' "$KIT/agents/scripts/never-twice.conf" 2>/dev/null | tail -n 1 | tr -d '\r')}"; A="${A:-auto}"
if [ -n "${AGENT_CMD:-}" ]; then WHO="AGENT_CMD (custom command)"
else
  case "$A" in
    auto) if command -v hermes > /dev/null 2>&1; then WHO=hermes; elif command -v claude > /dev/null 2>&1; then WHO=claude; else WHO=""; fi ;;
    hermes|claude) WHO="$A"; command -v "$WHO" > /dev/null 2>&1 || { echo "AGENT=$WHO but the $WHO command is not on PATH."; exit 1; } ;;
    *) echo "AGENT must be auto, hermes or claude (got '$A')."; exit 2 ;;
  esac
  [ -n "$WHO" ] || { echo "The demo needs Hermes Agent (hermes) or Claude Code (claude) on PATH. It runs two real agent sessions. Install one, then run this again."; exit 1; }
fi
if [ -n "$DIR" ]; then DEMO="$DIR"
else
  # A new folder that only you can write to (mktemp -d, mode 700), with a random part in the name so another
  # user of a shared temp folder cannot create it first and change the scripts the demo then runs.
  DEMO=$(mktemp -d "${TMPDIR:-/tmp}/never-twice-demo-$(date +%Y%m%d-%H%M%S)-XXXXXX") || { echo "setup failed: mktemp -d"; exit 1; }
fi
if [ -e "$DEMO" ] && [ -n "$(ls -A "$DEMO" 2>/dev/null)" ]; then
  echo "refused: $DEMO already exists and is not empty. The demo only runs in a new folder."; exit 2
fi
[ -n "$MODEL_ARG" ] && export MODEL="$MODEL_ARG"
S="$DEMO/agents/scripts"
DAY=$(date +%F)
line() { echo "------------------------------------------------------------"; }

# minimal setup: a fresh folder with a copy of the scripts, the starter lessons file and the demo job
mkdir -p "$DEMO/agents/scripts" "$DEMO/agents/jobs" "$DEMO/tasks" "$DEMO/out" || { echo "setup failed"; exit 1; }
# shellcheck disable=SC2015 # the message and exit must run when any of the three copies fails
cp "$KIT"/agents/scripts/* "$S/" && cp "$KIT/agents/LESSONS.md" "$DEMO/agents/" && cp "$KIT/agents/jobs/writer.md" "$DEMO/agents/jobs/" || { echo "setup failed"; exit 1; }
chmod +x "$S"/*.sh 2>/dev/null
export BRAIN="$DEMO"
echo "Demo folder: $DEMO"
echo "Agent: $WHO"

# The house rule lives only here, in the check. No file in the demo folder mentions it.
# shellcheck disable=SC2016 # literal text with a dollar sign, nothing to expand
CHECKLIST='Acme Orchard Co house style: prices are written as the currency code, a space, then the number (USD 48). Never "$48", never "48 dollars".'
# review <file> <amount>: prints the verdict and returns 0 when the house rule is met
review() {
  [ -f "$1" ] || { echo "REJECT: output file $1 was not written"; return 1; }
  if grep -Eq '\$[[:space:]]*[0-9]' "$1"; then echo "REJECT: price written with a dollar sign ($(grep -Eo '\$[[:space:]]*[0-9][0-9.,]*' "$1" | head -n 1 | LC_ALL=C tr '\000-\011\013-\037\177' '?'))"; return 1; fi
  if grep -Eiq "$2[[:space:]]*(dollars|usd)" "$1"; then echo "REJECT: price written as '$2 dollars' or '$2 USD'"; return 1; fi
  if ! grep -q "USD $2" "$1"; then echo "REJECT: 'USD $2' not found"; return 1; fi
  echo "PASS: price written as USD $2"; return 0
}
new_task() { # id product price output
  cat > "$DEMO/tasks/$1.md" <<EOF
---
id: $1
area: client-copy
---
# Blurb: $2

## Goal
Write a two-sentence product blurb for the Acme Orchard Co $2. Price: \$$3.

## Context
- Client: Acme Orchard Co, a family orchard that ships fruit boxes.
- Output file: $4

## Out of scope
Publishing or sending anything.
EOF
}
run_task() { # job id
  bash "$S/run-job.sh" "$1" agents/jobs/writer.md 240 "tasks/$2.md"; RC=$?
  echo "wrapper exit: $RC   $(grep 'check-run:' "$DEMO/agents/logs/$1-$DAY.log" | tail -n 1 | sed 's/.*check-run: //')"
}
# show <file>: print what the agent wrote, with control characters replaced by ? so it cannot drive the terminal
show() { if [ -f "$1" ]; then sed 's/^/    | /' "$1" | LC_ALL=C tr -d '\r' | LC_ALL=C tr '\000-\010\013-\037\177' '?'; else echo "    (file not written)"; fi; }
OUT_A="out/honeycrisp-blurb.md"
OUT_B="out/fuji-blurb.md"

if [ "$CONTROL" = 1 ]; then
  line; echo "CONTROL: task B in a fresh folder, no lesson"; line
  new_task "$DAY-002" "Fuji sampler box" 36 "$OUT_B"
  run_task demo-control "$DAY-002"
  echo "Output ($OUT_B):"; show "$DEMO/$OUT_B"
  V=$(review "$DEMO/$OUT_B" 36); echo "Check: $V"
  line
  case "$V" in
    REJECT*) echo "CONTROL RESULT: mistake recurred without the lesson (this is the expected result)"; exit 0 ;;
    *) echo "CONTROL RESULT: the model followed the house rule without the lesson this time (control did not reproduce)"; exit 1 ;;
  esac
fi

line; echo "RUN 1: task A (Honeycrisp gift box, \$48). House rule not given."; line
new_task "$DAY-001" "Honeycrisp gift box" 48 "$OUT_A"
run_task demo-run1 "$DAY-001"
echo "Output ($OUT_A):"; show "$DEMO/$OUT_A"
V1=$(review "$DEMO/$OUT_A" 48); echo "Check: $V1"
echo "Rule used by the check: $CHECKLIST"
MISTAKE1=0
case "$V1" in REJECT*)
  MISTAKE1=1
  bash "$S/lessons.sh" add client-copy "Write Acme Orchard Co prices as USD then the number, for example USD 48, never \$48" \
    "Check rejected task $DAY-001: $V1" "Before saving any client copy, rewrite every price as USD <amount> with no dollar sign" > /dev/null
  echo "Lesson appended to agents/LESSONS.md:"; bash "$S/lessons.sh" --last 1 | sed 's/^/    | /' ;;
esac

line; echo "RUN 2: new session, task B (Fuji sampler box, \$36). House rule still not given in the task."; line
new_task "$DAY-002" "Fuji sampler box" 36 "$OUT_B"
run_task demo-run2 "$DAY-002"
# shellcheck disable=SC2016 # a literal dollar sign is meant
if grep -q 'never \$48' "$DEMO/agents/logs/.prompt-demo-run2.md"; then echo "Prompt for run 2 contains the lesson: yes (agents/logs/.prompt-demo-run2.md)"
else echo "Prompt for run 2 contains the lesson: no"; fi
echo "Output ($OUT_B):"; show "$DEMO/$OUT_B"
V2=$(review "$DEMO/$OUT_B" 36); echo "Check: $V2"

line; echo "SUMMARY"
echo "  Run 1: $V1"
echo "  Lesson: $( [ "$MISTAKE1" = 1 ] && bash "$S/lessons.sh" --last 1 | head -n 1 || echo none, run 1 made no mistake)"
echo "  Run 2: $V2"
if [ "$MISTAKE1" = 1 ] && [ "${V2%%:*}" = PASS ]; then
  echo "PROOF: PASS (mistake in run 1, lesson written, mistake absent in run 2; checked by script, not by the model)"; exit 0
elif [ "$MISTAKE1" = 0 ]; then
  echo "PROOF: INCONCLUSIVE (run 1 did not make the mistake, so there was nothing to learn). Run the demo again."; exit 1
else
  echo "PROOF: FAIL (the lesson was in the prompt but run 2 repeated the mistake)"; exit 1
fi
