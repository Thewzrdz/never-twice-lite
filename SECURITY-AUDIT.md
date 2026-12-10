# Security self-assessment

This is a self-assessment carried out by Sebastian Perez with an AI agent, not a third-party audit or certification.

- Date of the assessment: 2026-12-09
- Commit assessed: `222ffedfe67667a6763f6a677149b390f94f073a` on `main` ("Never Twice Lite: lessons wrapper for Hermes Agent and Claude Code"), the only commit on `main`
- Scope: everything tracked in this repository and its full git history: the 16 files on `main` (the bash and PowerShell scripts under `agents/scripts/`, `never-twice.conf`, `agents/LESSONS.md`, `agents/jobs/writer.md`, `demo.sh`, `demo.ps1`, `docs/demo.gif`, `README.md`, `LICENSE`, `.gitattributes`, `.gitignore`). Every file was read. The AI agents the scripts start (Hermes Agent, Claude Code) are not in scope. The repository settings were read; the only setting changed was private vulnerability reporting.

## Tools and versions

| Tool | Version | Where it ran |
|---|---|---|
| gitleaks | 8.30.1 | Locally (built with Go 1.27.4, checked with `go version -m`) and in CI (release binary, SHA-256 checked) |
| ShellCheck | 0.11.0 | Locally and in CI (shellcheck-py 0.11.0.1, with uvx locally and pipx in CI) |
| PSScriptAnalyzer | 1.25.0 | Locally in Windows PowerShell 5.1.26100.9818 and in CI in pwsh on ubuntu-latest |
| bash | 5.3.15 locally (Git for Windows), Ubuntu runner bash in CI | `bash -n` and `tests/run.sh` |
| Windows PowerShell | 5.1.26100.9818 locally, 5.1.26100.33822 on windows-latest in CI | `tests/run.ps1` |
| yamllint | 1.38.0 | Locally with uvx and in CI |
| zizmor | 1.33.1 | Locally with uvx and in CI (offline mode) |
| gh | 2.100.0, used to read repository settings | Locally |

## Checks run and results

| Check | Command | Result |
|---|---|---|
| Secret scan, full history, all branches | `gitleaks git --redact --log-opts="--all" -v .` | Clean. 1 commit scanned on `main`, no leaks found. 12 commits scanned locally on this branch before this file was added and 11 in CI run 48437833675, no leaks found. |
| Env or key files ever committed | `git log --all --pretty=format: --name-only \| sort -u` and a search for `.env`, `.pem`, `.key`, `.p12`, `.pfx`, `id_rsa`, `id_ed25519`, `credentials`, `secret`, `wp-config` | Clean. 16 paths on `main`, 22 across all branches with this branch, none of these. CI repeats the check on the tracked files. |
| Dependency vulnerabilities (pip-audit, npm audit, govulncheck) | Not run | Not applicable: there is no package manifest and no third-party code. The scripts use bash, awk, sed, grep, cmp and timeout (or Windows PowerShell 5.1) from the host. |
| GitHub Actions pinning | Read `.github/workflows/ci.yml`; resolved the tag with `gh api repos/actions/checkout/git/ref/tags/v7.0.1` | There was no workflow on `main`. The new workflow pins `actions/checkout` to `3d3c42e5aac5ba805825da76410c181273ba90b1`, which is the commit the tag v7.0.1 points to. It is the only Action used. |
| Workflow analysis | `uvx zizmor==1.33.1 --offline .github/workflows` | Clean: no findings (4 suppressed by zizmor's default persona). With `--persona pedantic` it reports 1 low and 3 informational notes that the workflow has no concurrency setting; left as is. |
| Workflow token | Read the workflow and `gh api repos/Thewzrdz/never-twice-lite/actions/permissions/workflow` | Clean. `permissions: contents: read`; repository default is `read` and Actions cannot approve pull requests; no secrets are used; `persist-credentials: false` on every checkout; triggers are `push`, `pull_request` and `workflow_dispatch`, not `pull_request_target`. |
| Shell static analysis | `shellcheck agents/scripts/*.sh demo.sh` | 3 info notes on `main`, all in `demo.sh`: SC2015 at the setup copy line and SC2016 twice for literal dollar signs. All three are intended; each now has a disable directive with the reason (finding G). Clean on this branch, including `tests/*.sh`. ShellCheck did not find the logic problems in findings A to E; those were found by reading the scripts and reproducing them. |
| PowerShell static analysis | `Invoke-ScriptAnalyzer` on every `.ps1` and `.psm1` | On `main` in Windows PowerShell 5.1: 3 warnings (PSUseSingularNouns in `lessons.ps1`, PSPossibleIncorrectComparisonWithNull in `run-job.ps1`, PSUseShouldProcessForStateChangingFunctions in `demo.ps1`) and 5 information notes (PSAvoidUsingPositionalParameters). The first CI run, in pwsh, also reported PSAvoidOverwritingBuiltInCmdlets for `Write-Log` in `run-job.ps1`. All warnings fixed (finding F); the 5 information notes remain and CI fails only on warnings and errors. |
| Python static analysis (bandit) | Not run | Not applicable: no Python code. |
| YAML lint | `uvx yamllint==1.38.0 --strict -d "{extends: relaxed, rules: {line-length: disable}}" .` | Clean. The workflow is the only YAML file. |
| Script tests | `bash tests/run.sh` and `powershell -ExecutionPolicy Bypass -File tests/run.ps1` | There were no tests on `main`. On this branch: 14 bash tests pass in CI on Linux (13 locally on Windows, where the folder mode check is skipped) and 14 PowerShell tests pass locally and in CI on windows-latest. Both run the demo end to end with a stand-in agent. Run against the scripts from `main` (`KIT=<copy of main>`), the cases for findings A to E fail. |
| Demo with a real agent | `bash demo.sh` from a fresh clone of this branch | `Agent: hermes`, `PROOF: PASS`, exit 0. |
| SECURITY.md | Looked for the file | Missing. Added, finding I. |
| Repository settings | `gh api repos/Thewzrdz/never-twice-lite --jq .security_and_analysis` and the branch, rulesets, vulnerability-alerts and private-vulnerability-reporting endpoints | Secret scanning and push protection are enabled. Private vulnerability reporting was disabled; it was enabled with `gh api -X PUT repos/Thewzrdz/never-twice-lite/private-vulnerability-reporting` and a GET now returns `{"enabled":true}`. `main` has no branch protection and no ruleset, Dependabot alerts are disabled and the commit on `main` is not signed (open findings 1 to 3). |

CI runs these checks on every push to any branch and on every pull request (jobs `lint-and-test`, `windows-test` and `security` in `.github/workflows/ci.yml`). Before this change the repository had no CI. The first CI run, 48437372120, failed on the PSScriptAnalyzer warning that only pwsh reports; after the fix in `393b09d`, run 48437833675 passed all three jobs.

## NIST SP 800-218 SSDF v1.1 practices

Practice IDs and names are quoted from NIST SP 800-218, Secure Software Development Framework (SSDF) Version 1.1, February 2022 (https://nvlpubs.nist.gov/nistpubs/SpecialPublications/NIST.SP.800-218.pdf), fetched on 2026-12-09. This is a one-person repository with no releases, so several practices are not met or not applicable.

| ID | Practice | Status | Evidence |
|---|---|---|---|
| PO.1 | Define Security Requirements for Software Development | Partly met | The README states what the scripts do and that check-run only checks the lessons file; `SECURITY.md` now states the scope and how to report. There is no written list of security requirements. |
| PO.2 | Implement Roles and Responsibilities | Not applicable | One maintainer holds every role. There is no team to assign roles to or train. |
| PO.3 | Implement Supporting Toolchains | Met | `.github/workflows/ci.yml` jobs `lint-and-test`, `windows-test` and `security`; the Action is pinned to a commit SHA and every tool version is pinned. Before this change there was no toolchain. |
| PO.4 | Define and Use Criteria for Software Security Checks | Partly met | The criteria are encoded in CI: any ShellCheck note, PSScriptAnalyzer warning or error, failing test, gitleaks leak, tracked env or key file, yamllint or zizmor finding fails the run. `main` has no branch protection, so a red run does not block a merge (open finding 1). |
| PO.5 | Implement and Maintain Secure Environments for Software Development | Partly met | CI runs on GitHub-hosted runners with `permissions: contents: read` and `persist-credentials: false`. The maintainer's workstation was not assessed. |
| PS.1 | Protect All Forms of Code from Unauthorized Access and Tampering | Partly met | GitHub access control, secret scanning and push protection are enabled. `main` is not protected and commits are not signed (open findings 1 and 3). |
| PS.2 | Provide a Mechanism for Verifying Software Release Integrity | Not met | There are no releases, tags or checksums. Users clone `main`; the commit hash is the only integrity reference. |
| PS.3 | Archive and Protect Each Software Release | Not met | No releases are made. The git history on GitHub is the only archive. No SBOM is produced. |
| PW.1 | Design Software to Meet Security Requirements and Mitigate Security Risks | Partly met | The design has safety features: a hard timeout, a lock, a pause file and an append-only check of the lessons file. The threat model below was written in this assessment and findings A to E came from it; it did not exist before. |
| PW.2 | Review the Software Design to Verify Compliance with Security Requirements and Risk Information | Partly met | This self-review. There is no review by a second person. |
| PW.4 | Reuse Existing, Well-Secured Software When Feasible Instead of Duplicating Functionality | Met | The scripts call standard tools (awk, sed, grep, cmp, timeout, `mktemp`, .NET file APIs) and the agents' own command line interfaces. There are no bundled third-party components. |
| PW.5 | Create Source Code by Adhering to Secure Coding Practices | Partly met | Quoted variables, argument arrays instead of string commands for the agents, and the input checks added in this assessment. ShellCheck and PSScriptAnalyzer gate CI. There is no written coding standard. |
| PW.6 | Configure the Compilation, Interpreter, and Build Processes to Improve Executable Security | Not applicable | Nothing is compiled or built. The scripts run in the user's bash or PowerShell. |
| PW.7 | Review and/or Analyze Human-Readable Code to Identify Vulnerabilities and Verify Compliance with Security Requirements | Met | ShellCheck, `bash -n`, PSScriptAnalyzer, zizmor and yamllint run on every push and pull request; this review read every file. |
| PW.8 | Test Executable Code to Identify Vulnerabilities and Verify Compliance with Security Requirements | Partly met | `tests/run.sh` and `tests/run.ps1` test hostile inputs: a pre-created demo folder, line breaks and escape sequences in lessons and agent output, a job name with a path in it, and a project folder with `&` and a `.cmd` agent. The agents are replaced by stand-ins; only the demo was run against a real agent. |
| PW.9 | Configure Software to Have Secure Settings by Default | Partly met | The demo now uses a private temporary folder by default and the wrapper refuses unsafe job names. The default `PERMISSION_MODE=acceptEdits` lets Claude Code edit any file in the project folder without asking, and check-run checks only the lessons file (open finding 4). |
| RV.1 | Identify and Confirm Vulnerabilities on an Ongoing Basis | Partly met | gitleaks, the linters and the tests run on every push. Private vulnerability reporting is now enabled. There is no scheduled run and Dependabot alerts are disabled (open finding 2). |
| RV.2 | Assess, Prioritize, and Remediate Vulnerabilities | Partly met | Each finding below has a severity and is either fixed with a commit or listed as open with a reason. There is no written process for future reports beyond `SECURITY.md`. |
| RV.3 | Analyze Vulnerabilities to Identify Their Root Causes | Partly met | Each fix commit states the cause, and each fix was applied to both the bash and the PowerShell version where both had it (findings B, C and D). There is no recurring root cause review. |

## Threat model: MITRE ATT&CK techniques and MITRE D3FEND countermeasures

This models attacks on the repository as a software project and on the people who run its scripts. The scripts run with the user's rights and read input an attacker can influence: lessons and output files written by an AI agent that may have read hostile content, folder names, job names from a scheduler, and a shared temporary folder. ATT&CK IDs and names were checked on attack.mitre.org on 2026-12-09 (ATT&CK content v20.1); each page returned HTTP 200 without a redirect, the title matched, and none was marked deprecated or revoked. D3FEND IDs and names were checked on 2026-12-09 against `https://d3fend.mitre.org/api/technique/d3f:Name.json` (field `d3f:d3fend-id`) and the page `https://d3fend.mitre.org/technique/d3f:Name/` (D3FEND 1.6.0).

| Threat | ATT&CK technique | D3FEND countermeasure in this repository |
|---|---|---|
| A compromised GitHub Action or downloaded scanner runs in CI | T1195.001 Supply Chain Compromise: Compromise Software Dependencies and Development Tools (https://attack.mitre.org/techniques/T1195/001/) | D3-FH File Hashing (https://d3fend.mitre.org/technique/d3f:FileHashing/): the gitleaks tarball is checked against its SHA-256 before it runs. `actions/checkout` is pinned to a full commit SHA, which has no D3FEND technique of its own. ShellCheck, yamllint, zizmor and PSScriptAnalyzer are pinned by version only. |
| A change to the scripts that users then run on their machines and in scheduled jobs | T1195.002 Supply Chain Compromise: Compromise Software Supply Chain (https://attack.mitre.org/techniques/T1195/002/) | Gap. `main` has no branch protection and commits are not signed. |
| A pull request that changes the workflow or the tests so CI runs attacker code | T1677 Poisoned Pipeline Execution (https://attack.mitre.org/techniques/T1677/) | D3-UAP User Account Permissions (https://d3fend.mitre.org/technique/d3f:UserAccountPermissions/): the workflow token is limited to `contents: read`, the workflow uses `pull_request` and not `pull_request_target`, no secrets are passed, and checkout does not keep the token. |
| An API key or agent configuration committed by mistake | T1552.001 Unsecured Credentials: Credentials In Files (https://attack.mitre.org/techniques/T1552/001/) | D3-CS Credential Scrubbing (https://d3fend.mitre.org/technique/d3f:CredentialScrubbing/): gitleaks over the full history and a tracked-file check on every push, and push protection. |
| A folder name such as `b&pwned` makes cmd.exe run a second command when the agent is a `.cmd` file | T1059.003 Command and Scripting Interpreter: Windows Command Shell (https://attack.mitre.org/techniques/T1059/003/) | D3-DLV Domain Logic Validation (https://d3fend.mitre.org/technique/d3f:DomainLogicValidation/): `run-job.ps1` refuses cmd.exe metacharacters in the arguments of a `.cmd` or `.bat` agent, and both wrappers refuse job names that are not plain names (findings D and E). |
| An agent that read hostile content writes a lesson that hides a different rule behind a carriage return or escape sequence, and it reaches every later prompt; or it writes escape sequences into its output to fake the demo verdict on screen | T1565.001 Data Manipulation: Stored Data Manipulation (https://attack.mitre.org/techniques/T1565/001/) | D3-CV Content Validation (https://d3fend.mitre.org/technique/d3f:ContentValidation/): `lessons add` refuses control characters, `lessons check` and check-run fail on them, and the demos print agent output with control characters replaced (findings B and C). check-run checks only the lessons file (open finding 4). |
| Another local user creates the predictable demo folder in a shared `/tmp` first and changes the copied scripts before the demo runs them | T1574 Hijack Execution Flow (https://attack.mitre.org/techniques/T1574/) | D3-LFP Local File Permissions (https://d3fend.mitre.org/technique/d3f:LocalFilePermissions/): the demo folder is now created by `mktemp -d` with mode 700 and a random name (finding A). |

## Findings fixed

| ID | Severity | Finding | Fix |
|---|---|---|---|
| A | Medium | `demo.sh` used `TMPDIR/never-twice-demo-<date-time>` by default, a name anyone can predict, and only refused a folder that was not empty. Another user of a shared `/tmp` could create the empty folder first, keep write access to it, and change the copied scripts before `demo.sh` ran them with the victim's rights. (`demo.ps1` uses the per-user Windows temp folder, so it was left as is.) | `c4c7733`: the default folder is created by `mktemp -d` (mode 700, random suffix). Tested in `tests/run.sh`, which plants the predictable names and checks the mode on Linux. |
| B | Medium | `lessons.sh add` checked the area with grep, which works line by line, so an area with a line break passed and wrote a broken entry; `lessons.ps1 add` used a `$` anchor that also matches before a final line break. Neither refused a carriage return or escape character in the rule, why or how fields, and `check` (used by check-run after every agent run) accepted them, so a lesson could show one rule on screen and put another into every later prompt. `check` printed such lines raw to the terminal. | `e8b106c`: `add` refuses line breaks and control characters other than tab in every field; `check` fails on any line with one and prints lines with control characters replaced by `?`. Tested in `tests/run.sh` and `tests/run.ps1`, including check-run. |
| C | Low | `demo.sh` and `demo.ps1` printed the file the agent wrote straight to the terminal, so escape sequences in it could clear the screen or print a fake `PROOF` line, although the verdict is meant to come from the script. | `127312e`: agent output and the excerpt in the REJECT message are printed with control characters replaced. Tested in both test scripts with a stand-in agent that writes escape sequences. |
| D | Medium | `run-job.sh` and `run-job.ps1` put the job name into the log, lock, prompt and snapshot paths without a check, and delete the snapshot folder with `rm -rf` or `Remove-Item -Recurse -Force` before each run. A job name such as `x\..\..\..\victim` made `run-job.ps1` delete the folder `victim` next to `agents/` on the first run; `run-job.sh` did the same when the intermediate folder existed. | `c2a02f1`: both versions exit 2 unless the job name is letters, digits, dot, underscore and hyphen, starting with a letter or digit. Tested in both test scripts with a planted folder. |
| E | Medium | When the agent command resolves to a `.cmd` or `.bat` file, as npm and pip installs often do on Windows, `run-job.ps1` starts it through `cmd.exe /d /c`. Its quoting only handled spaces and quotes, so a project folder named `b&pwned` made cmd.exe run `pwned` as a second command (reproduced with a stand-in `pwned.cmd` that wrote a marker file). | `d2a9c5a`: `run-job.ps1` refuses to start a `.cmd` or `.bat` agent when an argument contains `& \| < > ^ % !` or a double quote, logs why and exits 2. Such a folder must be renamed to be used with a `.cmd` agent. Tested in `tests/run.ps1`. |
| F | Info | PSScriptAnalyzer warnings: PSUseSingularNouns, PSPossibleIncorrectComparisonWithNull, PSUseShouldProcessForStateChangingFunctions and, in pwsh only, PSAvoidOverwritingBuiltInCmdlets for `Write-Log`. None changed behaviour. | `4e967aa` and `393b09d`: private helpers renamed and the null comparison reordered. CI gate in `ae74499`. |
| G | Info | ShellCheck info notes SC2015 and SC2016 in `demo.sh`, all intended. | `20a59e2`: disable directives with the reason. CI gate in `ae74499`. |
| H | Medium | No CI: no secret scan, lint or test ran on any push or pull request. | `ae74499`: workflow with three jobs on every push and pull request, described above. |
| I | Low | No `SECURITY.md` and private vulnerability reporting disabled, so there was no private way to report a problem. | `4a63c0c`: `SECURITY.md` with the private reporting link. Private vulnerability reporting enabled in the repository settings. |

The README first screen now says what the project is, how to run it in four commands and what is not built yet (`60b76a0`).

## Findings still open

| ID | Severity | Finding | Why it is open |
|---|---|---|---|
| 1 | Medium | `main` has no branch protection or ruleset, so a failing CI run does not block a merge and history on `main` can be rewritten. | Repository setting; only private vulnerability reporting was in scope to change. The owner needs to add a ruleset that requires the CI checks. |
| 2 | Low | Dependabot alerts are disabled and there is no Dependabot configuration for the pinned Action. | There is no package manifest, so alerts would cover only the Action. Repository setting, out of scope for this change. |
| 3 | Low | Commits are not signed (the commit on `main` shows `verified: false`). | Needs a signing key set up by the owner. |
| 4 | Medium | The agent runs with the user's rights in the project folder, and with Claude Code the default `PERMISSION_MODE=acceptEdits` lets it edit any file there, including the scripts. check-run only checks that `LESSONS.md` was appended to. `AGENT_CMD` and `never-twice.conf` are trusted as code and settings. | This is the design of the tool and the README states that check-run only checks the lessons file. Limiting what the agent can change needs the agent's own sandbox settings. |
| 5 | Low | `run-job.ps1` writes the `AGENT_CMD` script to `GetTempFileName()` plus `.ps1` and the agent output to temp files in the user's temp folder, then runs or reads them. | The script only runs on Windows (it calls `powershell.exe` and `taskkill.exe`), where the temp folder is per user, so another user cannot plant the file. |
| 6 | Low | The new output filters replace 7-bit control characters only. Bytes 0x80 to 0x9F (C1 controls) are kept so UTF-8 text stays readable; a terminal set to interpret 8-bit C1 controls could still act on them. | Replacing them in bash would break UTF-8 text. Most UTF-8 terminals do not act on raw C1 bytes. |

## Review

Reviewer: Sebastian Perez, repository owner. The checks were run and this file was drafted with the AI agent named at the top. No third party reviewed this work.
