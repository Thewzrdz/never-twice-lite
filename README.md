# Never Twice Lite

![Demo](docs/demo.gif)

AI agents run through Hermes Agent or Claude Code forget everything between sessions, so a mistake fixed on Monday can come back on Tuesday. Never Twice Lite is a small wrapper that keeps an append-only lessons file and puts it into the prompt of every scheduled run, plus a check that the file was only appended to.

Run it (bash; needs git, and Claude Code or Hermes Agent on your PATH for the demo):

```bash
git clone https://github.com/Thewzrdz/never-twice-lite.git
cd never-twice-lite
bash tests/run.sh   # script checks with a stand-in agent, no model is called
bash demo.sh        # two real agent runs, usually a few minutes
```

Not built yet: real model runs were made on Windows 11 only (CI runs the scripts on Linux and Windows with a stand-in agent), the Hermes branch of `run-job.ps1` was only checked with a stub, and the demo is one task run once, not a measurement. The playbook, role prompts, skills, templates and setup scripts are only in the full kit (see Lite vs full kit below).

Security: see [SECURITY-AUDIT.md](SECURITY-AUDIT.md) for the latest self-assessment and [SECURITY.md](SECURITY.md) to report a vulnerability.

## How it works

```
 lessons.sh add  -->  agents/LESSONS.md   (append-only, one entry per lesson)
                            |
                            v
 run-job.sh  reads the last 50 lessons + every lesson in the task's area
     |       writes them, with your job instructions, into one prompt file
     v
 hermes chat -Q ... --query-file   or   claude -p (prompt on stdin)
     |       (hard timeout; or the command in AGENT_CMD)
     |
     v
 check-run.sh  confirms LESSONS.md only grew and new entries have the right format
```

1. A lesson is added with `lessons.sh add AREA "RULE" "WHY" "HOW"`. It is appended to `agents/LESSONS.md` in a fixed format.
2. `run-job.sh <job-name> <job-file> [timeout] [task-file]` builds the prompt: your job instructions, then the last 50 lessons plus every lesson whose area matches the `area:` line of the task file, then the task.
3. The wrapper runs one agent with a hard timeout. With Hermes Agent it runs `hermes chat -Q --in <folder> --query-file <prompt file>`. With Claude Code it runs `claude -p` with the prompt on standard input. `AGENT=auto` (the default) uses Hermes when the `hermes` command is on your PATH and Claude Code otherwise; set `AGENT=hermes` or `AGENT=claude` to choose. The lessons are in the prompt because the script put them there, not because the agent chose to read a file.
4. After the run, `check-run.sh` compares `LESSONS.md` with a snapshot taken before the run. Editing or deleting an old line fails the check, and so does a new entry in the wrong format.
5. `run-job.sh` exits non-zero if the agent command fails, times out (124) or the check fails (3). It skips the run when `agents/PAUSED` exists or the same job is already running (lock file).

## Requirements

- Hermes Agent (the `hermes` command) or Claude Code (the `claude` command), installed on your PATH with a working model. You need only one of them.
- One of: bash on macOS or Linux, Git Bash on Windows, or Windows PowerShell 5.1 or later.
- No Python, no Node. The bash scripts use standard tools (awk, sed, grep, cmp, and timeout, gtimeout or perl).

## Quick start

Bash (macOS, Linux, Git Bash):

```bash
git clone https://github.com/Thewzrdz/never-twice-lite.git
cd never-twice-lite
bash demo.sh            # two real agent runs, usually a few minutes
bash demo.sh --control  # optional: the second task again with no lesson
bash demo.sh --agent claude   # or --agent hermes; add --profile NAME to use a Hermes profile
```

PowerShell (Windows PowerShell 5.1 or later):

```powershell
git clone https://github.com/Thewzrdz/never-twice-lite.git
cd never-twice-lite
powershell -ExecutionPolicy Bypass -File demo.ps1
powershell -ExecutionPolicy Bypass -File demo.ps1 -Control   # optional control run
powershell -ExecutionPolicy Bypass -File demo.ps1 -Agent claude   # or -Agent hermes, -HermesProfile NAME
```

The demo prints which agent it is using (`Agent: hermes` or `Agent: claude`). It works in a new temporary folder and does not modify this repo. Each run has a 240 second timeout. The last line it prints is `PROOF: PASS`, `PROOF: FAIL` or `PROOF: INCONCLUSIVE`, decided by a script, not by the model.

## Add a lesson

Bash:

```bash
bash agents/scripts/lessons.sh add client-copy 'Write prices as USD 48, never $48' 'Reviewer rejected a blurb' 'Rewrite every price before saving'
bash agents/scripts/lessons.sh --last 3
bash agents/scripts/lessons.sh --area client-copy
bash agents/scripts/lessons.sh recurring     # areas or rules seen 3 or more times
bash agents/scripts/lessons.sh check         # exit 1 if any entry breaks the format
```

PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File agents\scripts\lessons.ps1 add client-copy 'Write prices as USD 48, never $48' 'Reviewer rejected a blurb' 'Rewrite every price before saving'
powershell -ExecutionPolicy Bypass -File agents\scripts\lessons.ps1 --last 3
```

The area is lowercase letters, digits and hyphens. The rule must not contain `|`. Each field is one line.

## Wire your own job through the wrapper

1. Write the instructions for the job in a markdown file, for example `agents/jobs/my-job.md`. See `agents/jobs/writer.md`.
2. Optionally write a task file with an `area:` line. Lessons in that area are always included, even if older than the last 50.
3. Run it, for example from cron or Task Scheduler:

```bash
bash agents/scripts/run-job.sh my-job agents/jobs/my-job.md 300 tasks/today.md
```

```powershell
powershell -ExecutionPolicy Bypass -File agents\scripts\run-job.ps1 my-job agents/jobs/my-job.md 300 tasks/today.md
```

The log is `agents/logs/<job-name>-<date>.log`, and the exact prompt that was sent is `agents/logs/.prompt-<job-name>.md`. Settings are in `agents/scripts/never-twice.conf`; an environment variable with the same name wins:

| Setting | Applies to | Meaning |
|---|---|---|
| `AGENT` | both | `auto` (default), `hermes` or `claude` |
| `MODEL` | both | passed as `hermes -m` or `claude --model`; empty uses the agent's own default |
| `HERMES_PROFILE` | Hermes | run under this profile (`hermes -p NAME`); empty uses the active profile |
| `MAX_TURNS`, `RUN_BUDGET` | Hermes | `hermes chat --max-turns` (default 30) and `--run-budget` in seconds (default 600) |
| `PERMISSION_MODE` | Claude Code | `--permission-mode`, default `acceptEdits`, so the agent can edit files in the repo folder without asking |
| `MAX_BUDGET_USD` | Claude Code | optional `--max-budget-usd` limit for one run |

The timeout argument of `run-job` is the hard stop for either agent. Which agent ran is written to the log (`agent=hermes` or `agent=claude`).

To run a different agent command, or a stub for testing, set `AGENT_CMD`; it replaces both agents. It runs with `BRAIN`, `JOB`, `PROMPT_FILE` and `TASK` in the environment. In bash it is run with `bash -c`; in PowerShell it is PowerShell code.

```bash
AGENT_CMD='echo "prompt has $(wc -l < "$PROMPT_FILE") lines"' bash agents/scripts/run-job.sh test agents/jobs/writer.md 60
```

## What the demo proves, and what it does not

It runs one task twice. Run 1 gets no lesson; when it breaks a house rule the model was never told, the demo script records a lesson. Run 2 gets the lesson through the wrapper, and a script checks the result. The control run does the second task with no lesson.

This shows the mechanism: a lesson recorded after a mistake reaches the next run's prompt, and the check is mechanical. It is one task, run once. It does not measure how often a lesson prevents a repeat mistake, and a model can ignore a lesson that is in its prompt. If run 1 does not make the mistake, the demo reports INCONCLUSIVE.

## Lite vs full kit

| | Lite (this repo) | Full kit |
|---|---|---|
| Wrapper (`run-job`), lessons, check-run and demo, in bash and PowerShell | yes | yes |
| Starter `LESSONS.md` | yes | yes |
| 8-chapter offline playbook with 7 diagrams | no | yes |
| Six agent role prompts | no | yes |
| Four Hermes skills | no | yes |
| Ten templates | no | yes |
| Setup and health-check scripts | no | yes |
| notify, approve, reject and dashboard scripts | no | yes |
| 7-day rollout plan | no | yes |

Full kit: https://premiumtechtools.com/products/never-twice/ ($99 one-time).

The full kit's scripts are written around Hermes Agent. This Lite repo can drive Hermes Agent or Claude Code, and its check-run only checks the lessons file.

## Tested on

Windows 11 only, so far, plus the CI checks on ubuntu-latest and windows-latest (stand-in agent, no model). Real model runs, each a single run, not a statistical sample:

- `bash demo.sh --agent claude` under Git Bash, with Claude Code and model `claude-sonnet-5-5`: `PROOF: PASS`.
- `bash demo.sh --agent hermes` under Git Bash, with Hermes Agent in a throwaway profile and model `claude-sonnet-5-5`: `PROOF: PASS`.
- `bash demo.sh --control` with Hermes: the mistake recurred without the lesson.
- `demo.ps1 -Agent claude` under Windows PowerShell 5.1: `PROOF: PASS`.

The Hermes branch of `run-job.ps1` was only checked with a stub `hermes.cmd` that records its arguments, not against a real Hermes run. The rest of the scripts (lessons, check-run, timeouts, agent selection, error exits) were run in both Git Bash and PowerShell with stub agents. The GIF above is the captured output of the Hermes run plus the control, with waits shortened. Not yet run on native Linux or macOS. Issues welcome.

## License

MIT, see `LICENSE`.
