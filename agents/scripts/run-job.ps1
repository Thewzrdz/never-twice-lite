# usage: run-job.ps1 <job-name> <job-file> [timeout-seconds] [task-file]
# Windows PowerShell version of run-job.sh, same steps and same log lines. <job-file> is a markdown file with the
# instructions for the job (path relative to the repo root, or absolute). Settings come from
# agents/scripts/never-twice.conf; an environment variable with the same name wins. Test hooks:
# BRAIN (folder that holds agents/, default: the folder this script is in), AGENT_CMD (PowerShell code run instead of
# the agent; it can read $env:PROMPT_FILE; an error or a failing last command makes the run exit non-zero).
# AGENT picks the agent: auto (default: hermes if the hermes command is on PATH, else claude), hermes or claude.
param([string]$Job, [string]$JobFile, [int]$Timeout = 300, [string]$Task = '')
if (-not $Job -or -not $JobFile) { [Console]::Error.WriteLine('usage: run-job.ps1 <job-name> <job-file> [timeout-seconds] [task-file]'); exit 2 }
# The job name becomes part of file names under agents/logs (and of a folder that is deleted with Remove-Item -Recurse), so it must be a plain name
if ($Job -cnotmatch '^[A-Za-z0-9][A-Za-z0-9._-]*\z') { [Console]::Error.WriteLine('run-job.ps1: the job name must be letters, digits, dot, underscore and hyphen, starting with a letter or digit'); exit 2 }
$Brain = if ($env:BRAIN) { $env:BRAIN } else { Split-Path (Split-Path $PSScriptRoot) }
$env:BRAIN = $Brain
$S = Join-Path $Brain 'agents/scripts'
$Logs = Join-Path $Brain 'agents/logs'
$Lock = Join-Path $Logs ".$Job.lock"
$Today = Get-Date -Format 'yyyy-MM-dd'
$Log = Join-Path $Logs "$Job-$Today.log"
$Utf8 = New-Object System.Text.UTF8Encoding $false
New-Item -ItemType Directory -Force -Path $Logs | Out-Null

function Write-RunLog([string]$m) { [IO.File]::AppendAllText($Log, "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') [$Job] $m`n", $Utf8) }
function Conf([string]$k, [string]$d) {
  $e = [Environment]::GetEnvironmentVariable($k); if ($null -ne $e) { return $e }
  $f = Join-Path $S 'never-twice.conf'
  if (Test-Path $f) { $l = Get-Content $f | Where-Object { $_ -match "^$k=" } | Select-Object -Last 1; if ($l) { $v = $l.Substring($k.Length + 1).Trim(); if ($v) { return $v } } }
  return $d
}
function Quote([string]$a) { if ($a -match '[\s"]') { return '"' + ($a -replace '"', '\"') + '"' } return $a }
# hard timeout: start the process, wait, kill the whole process tree after $secs (exit 124)
function Invoke-Timed([string]$file, [string[]]$argv, [int]$secs, [string]$stdin = '', [string]$cwd = '') {
  $out = [IO.Path]::GetTempFileName(); $err = [IO.Path]::GetTempFileName()
  $sp = @{ FilePath = $file; NoNewWindow = $true; PassThru = $true; RedirectStandardOutput = $out; RedirectStandardError = $err }
  if ($argv.Count -gt 0) { $sp.ArgumentList = (($argv | ForEach-Object { Quote $_ }) -join ' ') }
  if ($stdin) { $sp.RedirectStandardInput = $stdin }
  if ($cwd) { $sp.WorkingDirectory = $cwd }
  $p = Start-Process @sp
  $null = $p.Handle
  if ($p.WaitForExit($secs * 1000)) { $p.WaitForExit(); $code = $p.ExitCode } else { & taskkill.exe /T /F /PID $p.Id 2>&1 | Out-Null; $p.WaitForExit(5000) | Out-Null; $code = 124 }
  foreach ($f in $out, $err) { $t = [IO.File]::ReadAllText($f); if ($t) { [IO.File]::AppendAllText($Log, $t, $Utf8) }; Remove-Item $f -Force -ErrorAction SilentlyContinue }
  return $code
}

if (Test-Path (Join-Path $Brain $JobFile)) { $JobFile = Join-Path $Brain $JobFile }
if (-not (Test-Path $JobFile)) { [Console]::Error.WriteLine("run-job.ps1: job file not found: $JobFile"); exit 2 }
$JobFile = (Resolve-Path $JobFile).Path
if ($Task) {
  if (Test-Path (Join-Path $Brain $Task)) { $Task = Join-Path $Brain $Task }
  if (-not (Test-Path $Task)) { [Console]::Error.WriteLine("run-job.ps1: task file not found: $Task"); exit 2 }
  $Task = (Resolve-Path $Task).Path
}

# 1. pause switch: create agents/PAUSED to make every job skip
if (Test-Path (Join-Path $Brain 'agents/PAUSED')) { Write-RunLog 'paused, skipping'; exit 0 }

# 2. lock file with stale-lock recovery (older than 2x timeout)
if (Test-Path $Lock) {
  $age = [int]((Get-Date) - (Get-Item $Lock).LastWriteTime).TotalSeconds
  if ($age -lt $Timeout * 2) { Write-RunLog 'locked, skipping'; exit 0 }
  Write-RunLog "stale lock removed (${age}s old)"
}
[IO.File]::WriteAllText($Lock, "$PID")
try {
  # 3. build the prompt: job instructions and lessons go into every run
  $area = ''
  if ($Task) { $m = Select-String -LiteralPath $Task -Pattern '^area:\s*(.+)$' | Select-Object -First 1; if ($m) { $area = $m.Matches[0].Groups[1].Value.Trim() } }
  $PromptFile = Join-Path $Logs ".prompt-$Job.md"
  $areaLabel = if ($area) { $area } else { 'none' }
  $relJob = $JobFile.Substring([Math]::Min($JobFile.Length, $Brain.Length)).TrimStart('\', '/')
  $sb = New-Object System.Text.StringBuilder
  [void]$sb.Append("# Job $Job, $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')`nYour working directory is the project root. Everything below is already loaded for you.`n")
  [void]$sb.Append("`n## Job instructions ($relJob)`n`n" + [IO.File]::ReadAllText($JobFile))
  [void]$sb.Append("`n## Lessons (last 50, plus every entry in area: $areaLabel)`n`n")
  $lessonArgs = @('--prompt'); if ($area) { $lessonArgs += $area }
  [void]$sb.Append(((& (Join-Path $S 'lessons.ps1') @lessonArgs) -join "`n") + "`n")
  if ($Task) {
    $rel = $Task.Substring([Math]::Min($Task.Length, $Brain.Length)).TrimStart('\', '/')
    [void]$sb.Append("## Task ($rel)`n`n" + [IO.File]::ReadAllText($Task) + "`n## Instruction`nDo this one task now. The lessons above are binding. End with a short summary of what you did.`n")
  } else {
    [void]$sb.Append("## Instruction`nRun job $Job now, following the job instructions. The lessons above are binding. End with a short summary of what you did.`n")
  }
  [IO.File]::WriteAllText($PromptFile, $sb.ToString(), $Utf8)
  $Snap = Join-Path $Logs ".snapshot-$Job"
  if (Test-Path $Snap) { Remove-Item $Snap -Recurse -Force }
  & (Join-Path $S 'check-run.ps1') snapshot $Snap

  # 4. run with hard timeout
  $who = 'AGENT_CMD'
  if (-not $env:AGENT_CMD) {
    $who = (Conf 'AGENT' 'auto').ToLower()
    if ($who -eq 'auto') { if (Get-Command hermes -ErrorAction SilentlyContinue) { $who = 'hermes' } elseif (Get-Command claude -ErrorAction SilentlyContinue) { $who = 'claude' } else { $who = 'none' } }
    if ($who -eq 'none') { [Console]::Error.WriteLine('run-job.ps1: no agent found. Install Hermes Agent (hermes) or Claude Code (claude), or set AGENT_CMD.'); exit 127 }
    if ($who -ne 'hermes' -and $who -ne 'claude') { [Console]::Error.WriteLine("run-job.ps1: AGENT must be auto, hermes or claude (got '$who')."); exit 2 }
    if (-not (Get-Command $who -ErrorAction SilentlyContinue)) { [Console]::Error.WriteLine("run-job.ps1: AGENT=$who but the $who command is not on PATH."); exit 127 }
  }
  Write-RunLog "start task=$(if ($Task) { $Task } else { 'none' }) area=$areaLabel agent=$who"
  $env:JOB = $Job; $env:PROMPT_FILE = $PromptFile; $env:TASK = $Task
  if ($who -eq 'AGENT_CMD') {
    $stub = [IO.Path]::GetTempFileName() + '.ps1'
    # AGENT_CMD is PowerShell code. A terminating error, or a last statement that failed, makes the run exit non-zero (like bash -c)
    $wrapped = "`$ErrorActionPreference = 'Stop'`ntry {`n" + $env:AGENT_CMD + "`nif (-not `$?) { if (`$LASTEXITCODE) { exit `$LASTEXITCODE } else { exit 1 } }`n} catch { [Console]::Error.WriteLine(`$_.ToString()); exit 1 }`n"
    [IO.File]::WriteAllText($stub, $wrapped, $Utf8)
    $code = Invoke-Timed 'powershell.exe' @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $stub) $Timeout
    Remove-Item $stub -Force -ErrorAction SilentlyContinue
  } else {
    $h = Get-Command $who -ErrorAction SilentlyContinue
    $model = Conf 'MODEL' ''
    if ($who -eq 'hermes') {
      # Hermes Agent in quiet mode: the prompt is read from a file, --in sets the project root as working directory
      $argv = @()
      $hp = Conf 'HERMES_PROFILE' ''; if ($hp) { $argv += @('-p', $hp) }
      $argv += @('chat', '-Q', '--in', $Brain, '--query-file', $PromptFile, '--max-turns', (Conf 'MAX_TURNS' '30'), '--run-budget', (Conf 'RUN_BUDGET' '600'))
      if ($model) { $argv += @('-m', $model) }
      $stdin = ''; $cwd = ''
    } else {
      # Claude Code in print mode: the prompt goes in on standard input, the working directory is the project root
      $argv = @('-p', '--permission-mode', (Conf 'PERMISSION_MODE' 'acceptEdits'))
      if ($model) { $argv += @('--model', $model) }
      $budget = Conf 'MAX_BUDGET_USD' ''; if ($budget) { $argv += @('--max-budget-usd', $budget) }
      $stdin = $PromptFile; $cwd = $Brain
    }
    $exe = $h.Source
    $code = $null
    if ($exe -match '\.(cmd|bat)$') {
      # cmd.exe parses the whole command line again, so a project folder or setting with & | < > ^ % ! or " in it would run as a command
      $unsafe = @(@($exe) + $argv | Where-Object { $_ -match '[&|<>^%!"\r\n]' })
      if ($unsafe.Count -gt 0) {
        Write-RunLog "refused: $exe is a .cmd or .bat file and an argument contains a character cmd.exe interprets: $($unsafe[0] -replace '[\x00-\x1F\x7F]', '?')"
        [Console]::Error.WriteLine("run-job.ps1: not starting $who through cmd.exe because an argument contains one of & | < > ^ % ! or a quote (move the project to a folder without them)")
        $code = 2
      }
      $argv = @('/d', '/c', $exe) + $argv; $exe = 'cmd.exe'
    }
    if ($null -eq $code) { $code = Invoke-Timed $exe $argv $Timeout $stdin $cwd }
  }
  Write-RunLog "end exit=$code"

  # 5. mechanical check of what the run changed
  $check = @(& (Join-Path $S 'check-run.ps1') verify $Snap); $checked = $LASTEXITCODE
  foreach ($l in $check) { Write-RunLog "check-run: $l" }
  if ($checked -ne 0 -and $code -eq 0) { $code = 3 }

  # 6. failure: say so on standard error and in the log
  if ($code -ne 0) {
    $why = "exit $code"
    if ($checked -ne 0) { $why = 'check-run ' + (@($check | Where-Object { $_ -like 'FAIL*' }) | Select-Object -First 1) }
    Write-RunLog "FAILED ($why)"
    [Console]::Error.WriteLine("run-job.ps1: $Job failed ($why). See agents/logs/$Job-$Today.log")
  }
  exit $code
} finally {
  Remove-Item $Lock -Force -ErrorAction SilentlyContinue
}
