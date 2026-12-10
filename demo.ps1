# usage: powershell -ExecutionPolicy Bypass -File demo.ps1 [-Control] [-Dir PATH] [-Model MODEL] [-Agent auto|hermes|claude] [-HermesProfile NAME]
# Windows PowerShell version of demo.sh. Short proof (usually a few minutes) of the lessons loop in a separate demo
# folder (never your own project).
#   Run 1: an agent writes a product blurb. A house rule it was never told about says prices are written as
#          "USD 48". A check in this script (not the model) rejects the work, and a lesson is added with lessons.ps1.
#   Run 2: a new session gets a similar task. The wrapper puts the lesson into the prompt.
#   -Control: run only the second task in a fresh folder with no lesson, to show the mistake recurs.
# Uses Hermes Agent or Claude Code and your model (AGENT setting, or AGENT_CMD, see the README). Each run has a 240 second hard timeout (the wrapper kills the run).
param([switch]$Control, [string]$Dir = '', [string]$Model = '', [string]$Agent = '', [string]$HermesProfile = '')
$Kit = $PSScriptRoot
if ($Agent) { $env:AGENT = $Agent }
if ($HermesProfile) { $env:HERMES_PROFILE = $HermesProfile }
# which agent: the same rule run-job.ps1 uses (environment, then never-twice.conf, then auto)
$a = $env:AGENT
if (-not $a) { $cf = Join-Path $Kit 'agents/scripts/never-twice.conf'; if (Test-Path $cf) { $l = Get-Content $cf | Where-Object { $_ -match '^AGENT=' } | Select-Object -Last 1; if ($l) { $a = $l.Substring(6).Trim() } } }
if (-not $a) { $a = 'auto' }
$a = $a.ToLower()
if ($env:AGENT_CMD) { $Who = 'AGENT_CMD (custom command)' }
else {
  if ($a -eq 'auto') { if (Get-Command hermes -ErrorAction SilentlyContinue) { $a = 'hermes' } elseif (Get-Command claude -ErrorAction SilentlyContinue) { $a = 'claude' } else { $a = '' } }
  elseif ($a -ne 'hermes' -and $a -ne 'claude') { Write-Output "AGENT must be auto, hermes or claude (got '$a')."; exit 2 }
  elseif (-not (Get-Command $a -ErrorAction SilentlyContinue)) { Write-Output "AGENT=$a but the $a command is not on PATH."; exit 1 }
  if (-not $a) { Write-Output 'The demo needs Hermes Agent (hermes) or Claude Code (claude) on PATH. It runs two real agent sessions. Install one, then run this again.'; exit 1 }
  $Who = $a
}
if (-not $Dir) { $Dir = Join-Path ([IO.Path]::GetTempPath()) ('never-twice-demo-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) }
if ((Test-Path $Dir) -and @(Get-ChildItem -LiteralPath $Dir -Force).Count -gt 0) {
  Write-Output "refused: $Dir already exists and is not empty. The demo only runs in a new folder."; exit 2
}
if ($Model) { $env:MODEL = $Model }

# minimal setup: a fresh folder with a copy of the scripts, the starter lessons file and the demo job
foreach ($d in 'agents/scripts', 'agents/jobs', 'tasks', 'out') { New-Item -ItemType Directory -Force -Path (Join-Path $Dir $d) | Out-Null }
$Demo = (Resolve-Path $Dir).Path
Copy-Item (Join-Path $Kit 'agents/scripts/*') (Join-Path $Demo 'agents/scripts') -Force
Copy-Item (Join-Path $Kit 'agents/LESSONS.md') (Join-Path $Demo 'agents') -Force
Copy-Item (Join-Path $Kit 'agents/jobs/writer.md') (Join-Path $Demo 'agents/jobs') -Force
$env:BRAIN = $Demo
$S = Join-Path $Demo 'agents\scripts'
$Day = Get-Date -Format 'yyyy-MM-dd'
$Utf8 = New-Object System.Text.UTF8Encoding $false
$Line = '------------------------------------------------------------'
Write-Output "Demo folder: $Demo"
Write-Output "Agent: $Who"

# The house rule lives only here, in the check. No file in the demo folder mentions it.
$Checklist = 'Acme Orchard Co house style: prices are written as the currency code, a space, then the number (USD 48). Never "$48", never "48 dollars".'
function Review([string]$file, [string]$amount) {
  if (-not (Test-Path $file)) { return "REJECT: output file $file was not written" }
  $t = [IO.File]::ReadAllText($file)
  $m = [regex]::Match($t, '\$\s*[0-9][0-9.,]*')
  if ($m.Success) { return "REJECT: price written with a dollar sign ($($m.Value -replace '[\x00-\x1F\x7F]', '?'))" }
  if ($t -match "$amount\s*(dollars|usd)") { return "REJECT: price written as '$amount dollars' or '$amount USD'" }
  if (-not $t.Contains("USD $amount")) { return "REJECT: 'USD $amount' not found" }
  return "PASS: price written as USD $amount"
}
function Write-TaskFile([string]$id, [string]$product, [string]$price, [string]$out) {
  $body = @"
---
id: $id
area: client-copy
---
# Blurb: $product

## Goal
Write a two-sentence product blurb for the Acme Orchard Co $product. Price: `$$price.

## Context
- Client: Acme Orchard Co, a family orchard that ships fruit boxes.
- Output file: $out

## Out of scope
Publishing or sending anything.
"@
  [IO.File]::WriteAllText((Join-Path $Demo "tasks\$id.md"), ($body -replace "`r`n", "`n"), $Utf8)
}
function Invoke-Task([string]$job, [string]$id) {
  & (Join-Path $S 'run-job.ps1') $job 'agents/jobs/writer.md' 240 "tasks/$id.md"; $rc = $LASTEXITCODE
  $last = Select-String -LiteralPath (Join-Path $Demo "agents\logs\$job-$Day.log") -Pattern 'check-run: (.*)' | Select-Object -Last 1
  $c = ''; if ($last) { $c = $last.Matches[0].Groups[1].Value }
  Write-Output "wrapper exit: $rc   $c"
}
# Show-File: print what the agent wrote, with control characters replaced by ? so it cannot drive the terminal
function Show-File([string]$f) { if (Test-Path $f) { Get-Content $f | ForEach-Object { '    | ' + ($_ -replace '[\x00-\x08\x0B-\x1F\x7F]', '?') } } else { '    (file not written)' } }
$OutA = 'out/honeycrisp-blurb.md'
$OutB = 'out/fuji-blurb.md'

if ($Control) {
  Write-Output $Line; Write-Output 'CONTROL: task B in a fresh folder, no lesson'; Write-Output $Line
  Write-TaskFile "$Day-002" 'Fuji sampler box' '36' $OutB
  Invoke-Task 'demo-control' "$Day-002"
  Write-Output "Output ($OutB):"; Show-File (Join-Path $Demo $OutB)
  $v = Review (Join-Path $Demo $OutB) '36'; Write-Output "Check: $v"
  Write-Output $Line
  if ($v -like 'REJECT*') { Write-Output 'CONTROL RESULT: mistake recurred without the lesson (this is the expected result)'; exit 0 }
  Write-Output 'CONTROL RESULT: the model followed the house rule without the lesson this time (control did not reproduce)'; exit 1
}

Write-Output $Line; Write-Output 'RUN 1: task A (Honeycrisp gift box, $48). House rule not given.'; Write-Output $Line
Write-TaskFile "$Day-001" 'Honeycrisp gift box' '48' $OutA
Invoke-Task 'demo-run1' "$Day-001"
Write-Output "Output ($OutA):"; Show-File (Join-Path $Demo $OutA)
$v1 = Review (Join-Path $Demo $OutA) '48'; Write-Output "Check: $v1"
Write-Output "Rule used by the check: $Checklist"
$mistake1 = $v1 -like 'REJECT*'
if ($mistake1) {
  & (Join-Path $S 'lessons.ps1') add client-copy 'Write Acme Orchard Co prices as USD then the number, for example USD 48, never $48' "Check rejected task ${Day}-001: $v1" 'Before saving any client copy, rewrite every price as USD <amount> with no dollar sign' | Out-Null
  Write-Output 'Lesson appended to agents/LESSONS.md:'; & (Join-Path $S 'lessons.ps1') --last 1 | ForEach-Object { "    | $_" }
}

Write-Output $Line; Write-Output 'RUN 2: new session, task B (Fuji sampler box, $36). House rule still not given in the task.'; Write-Output $Line
Write-TaskFile "$Day-002" 'Fuji sampler box' '36' $OutB
Invoke-Task 'demo-run2' "$Day-002"
$hasLesson = [IO.File]::ReadAllText((Join-Path $Demo 'agents\logs\.prompt-demo-run2.md')).Contains('never $48')
Write-Output ("Prompt for run 2 contains the lesson: " + $(if ($hasLesson) { 'yes (agents/logs/.prompt-demo-run2.md)' } else { 'no' }))
Write-Output "Output ($OutB):"; Show-File (Join-Path $Demo $OutB)
$v2 = Review (Join-Path $Demo $OutB) '36'; Write-Output "Check: $v2"

Write-Output $Line; Write-Output 'SUMMARY'
Write-Output "  Run 1: $v1"
if ($mistake1) { Write-Output "  Lesson: $((& (Join-Path $S 'lessons.ps1') --last 1) | Select-Object -First 1)" } else { Write-Output '  Lesson: none, run 1 made no mistake' }
Write-Output "  Run 2: $v2"
if ($mistake1 -and $v2 -like 'PASS*') { Write-Output 'PROOF: PASS (mistake in run 1, lesson written, mistake absent in run 2; checked by script, not by the model)'; exit 0 }
if (-not $mistake1) { Write-Output 'PROOF: INCONCLUSIVE (run 1 did not make the mistake, so there was nothing to learn). Run the demo again.'; exit 1 }
Write-Output 'PROOF: FAIL (the lesson was in the prompt but run 2 repeated the mistake)'; exit 1
