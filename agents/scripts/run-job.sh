#!/usr/bin/env bash
# usage: run-job.sh <job-name> <job-file> [timeout-seconds] [task-file]
# Runs on Linux, macOS and Git Bash. <job-file> is a markdown file with the instructions for the job
# (path relative to the repo root, or absolute). Settings come from agents/scripts/never-twice.conf; an
# environment variable with the same name wins. Test hooks: BRAIN (folder that holds agents/, default: the
# folder this script is in), AGENT_CMD (command run instead of the agent; it can read $PROMPT_FILE).
# AGENT picks the agent: auto (default: hermes if the hermes command is on PATH, else claude), hermes or claude.
set -u
[ $# -ge 2 ] || { echo "usage: run-job.sh <job-name> <job-file> [timeout-seconds] [task-file]" >&2; exit 2; }
JOB="$1"; JOBFILE="$2"; TIMEOUT="${3:-300}"; TASK="${4:-}"
# The job name becomes part of file names under agents/logs (and of a folder that is deleted with rm -rf), so it must be a plain name
case "$JOB" in ''|[!A-Za-z0-9]*|*[!A-Za-z0-9._-]*) echo "run-job.sh: the job name must be letters, digits, dot, underscore and hyphen, starting with a letter or digit" >&2; exit 2;; esac
BRAIN="${BRAIN:-$(cd "$(dirname "$0")/../.." && pwd)}"
SCRIPTS="$BRAIN/agents/scripts"
LOGDIR="$BRAIN/agents/logs"
LOCK="$LOGDIR/.$JOB.lock"
TODAY=$(date +%F)
LOG="$LOGDIR/$JOB-$TODAY.log"
mkdir -p "$LOGDIR"

log() { echo "$(date '+%F %T') [$JOB] $*" >> "$LOG"; }

# settings: environment first, then never-twice.conf, then the default given here
conf() {
  if printenv "$1" > /dev/null; then printenv "$1"; return; fi
  V=$(sed -n "s/^$1=//p" "$SCRIPTS/never-twice.conf" 2>/dev/null | tail -n 1 | tr -d '\r')
  echo "${V:-$2}"
}

native() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s\n' "$1"; fi; }

# which agent runs the job (AGENT_CMD, when set, replaces both)
pick_agent() {
  A=$(conf AGENT auto); [ -n "$A" ] || A=auto
  case "$A" in
    auto) if command -v hermes >/dev/null 2>&1; then echo hermes; elif command -v claude >/dev/null 2>&1; then echo claude; else echo none; fi ;;
    hermes|claude) echo "$A" ;;
    *) echo "bad:$A" ;;
  esac
}

# hard timeout: timeout (Linux, Git Bash), else gtimeout (macOS coreutils), else a perl alarm
run_timed() {
  SECS="$1"; shift
  if command -v timeout >/dev/null 2>&1; then timeout "$SECS" "$@"
  elif command -v gtimeout >/dev/null 2>&1; then gtimeout "$SECS" "$@"
  else perl -e '$t = shift; $p = fork; if (!$p) { exec @ARGV; exit 127 } $SIG{ALRM} = sub { kill 15, $p; exit 124 }; alarm $t; waitpid $p, 0; exit($? & 127 ? 128 + ($? & 127) : $? >> 8)' "$SECS" "$@"
  fi
}

[ -f "$BRAIN/$JOBFILE" ] && JOBFILE="$BRAIN/$JOBFILE"
[ -f "$JOBFILE" ] || { echo "run-job.sh: job file not found: $JOBFILE" >&2; exit 2; }
if [ -n "$TASK" ]; then
  [ -f "$BRAIN/$TASK" ] && TASK="$BRAIN/$TASK"
  [ -f "$TASK" ] || { echo "run-job.sh: task file not found: $TASK" >&2; exit 2; }
fi

# 1. pause switch: create agents/PAUSED to make every job skip
[ -f "$BRAIN/agents/PAUSED" ] && { log "paused, skipping"; exit 0; }

# 2. lock file with stale-lock recovery (older than 2x timeout)
if [ -f "$LOCK" ]; then
  MTIME=$(stat -c %Y "$LOCK" 2>/dev/null || stat -f %m "$LOCK" 2>/dev/null || echo 0)
  AGE=$(( $(date +%s) - MTIME ))
  if [ "$AGE" -lt $(( TIMEOUT * 2 )) ]; then log "locked, skipping"; exit 0; fi
  log "stale lock removed (${AGE}s old)"
fi
echo $$ > "$LOCK"
trap 'rm -f "$LOCK"' EXIT

# 3. build the prompt: job instructions and lessons go into every run, so memory does not depend on the agent
AREA=""
[ -n "$TASK" ] && AREA=$(sed -n 's/^area:[[:space:]]*//p' "$TASK" | head -n 1 | tr -d '\r')
PROMPT_FILE="$LOGDIR/.prompt-$JOB.md"
{
  echo "# Job $JOB, $(date '+%F %T')"
  echo "Your working directory is the project root. Everything below is already loaded for you."
  echo; echo "## Job instructions (${JOBFILE#"$BRAIN/"})"; echo; cat "$JOBFILE"
  echo; echo "## Lessons (last 50, plus every entry in area: ${AREA:-none})"; echo
  bash "$SCRIPTS/lessons.sh" --prompt "$AREA"
  if [ -n "$TASK" ]; then
    echo "## Task (${TASK#"$BRAIN/"})"; echo; cat "$TASK"; echo
    echo "## Instruction"; echo "Do this one task now. The lessons above are binding. End with a short summary of what you did."
  else
    echo "## Instruction"; echo "Run job $JOB now, following the job instructions. The lessons above are binding. End with a short summary of what you did."
  fi
} > "$PROMPT_FILE"
SNAP="$LOGDIR/.snapshot-$JOB"
rm -rf "$SNAP"
bash "$SCRIPTS/check-run.sh" snapshot "$SNAP"

# 4. run with hard timeout
if [ -n "${AGENT_CMD:-}" ]; then WHO=AGENT_CMD; else
  WHO=$(pick_agent)
  case "$WHO" in
    none) echo "run-job.sh: no agent found. Install Hermes Agent (hermes) or Claude Code (claude), or set AGENT_CMD." >&2; exit 127 ;;
    bad:*) echo "run-job.sh: AGENT must be auto, hermes or claude (got '${WHO#bad:}')." >&2; exit 2 ;;
  esac
  command -v "$WHO" >/dev/null 2>&1 || { echo "run-job.sh: AGENT=$WHO but the $WHO command is not on PATH." >&2; exit 127; }
fi
log "start task=${TASK:-none} area=${AREA:-none} agent=$WHO"
export BRAIN JOB PROMPT_FILE TASK
if [ "$WHO" = AGENT_CMD ]; then
  run_timed "$TIMEOUT" bash -c "$AGENT_CMD" >> "$LOG" 2>&1
elif [ "$WHO" = hermes ]; then
  # Hermes Agent in quiet mode: the prompt is read from a file, --in sets the project root as working directory
  set -- chat -Q --in "$(native "$BRAIN")" --query-file "$(native "$PROMPT_FILE")" \
    --max-turns "$(conf MAX_TURNS 30)" --run-budget "$(conf RUN_BUDGET 600)"
  MODEL=$(conf MODEL ""); [ -n "$MODEL" ] && set -- "$@" -m "$MODEL"
  PROFILE=$(conf HERMES_PROFILE ""); [ -n "$PROFILE" ] && set -- -p "$PROFILE" "$@"
  run_timed "$TIMEOUT" hermes "$@" >> "$LOG" 2>&1
else
  # Claude Code in print mode: the prompt goes in on standard input, the working directory is the project root
  set -- -p --permission-mode "$(conf PERMISSION_MODE acceptEdits)"
  MODEL=$(conf MODEL ""); [ -n "$MODEL" ] && set -- "$@" --model "$MODEL"
  BUDGET=$(conf MAX_BUDGET_USD ""); [ -n "$BUDGET" ] && set -- "$@" --max-budget-usd "$BUDGET"
  ( cd "$BRAIN" && run_timed "$TIMEOUT" claude "$@" < "$PROMPT_FILE" ) >> "$LOG" 2>&1
fi
CODE=$?
log "end exit=$CODE"

# 5. mechanical check of what the run changed
CHECK=$(bash "$SCRIPTS/check-run.sh" verify "$SNAP" 2>&1); CHECKED=$?
echo "$CHECK" | while IFS= read -r L; do log "check-run: $L"; done
if [ "$CHECKED" -ne 0 ] && [ "$CODE" -eq 0 ]; then CODE=3; fi

# 6. failure: say so on standard error and in the log
if [ "$CODE" -ne 0 ]; then
  WHY="exit $CODE"; [ "$CHECKED" -ne 0 ] && WHY="check-run $(echo "$CHECK" | grep -m 1 '^FAIL')"
  log "FAILED ($WHY)"
  echo "run-job.sh: $JOB failed ($WHY). See agents/logs/$JOB-$TODAY.log" >&2
fi
exit "$CODE"
