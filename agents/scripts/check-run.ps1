# check-run.ps1: Windows PowerShell version of check-run.sh.
#   check-run.ps1 snapshot <dir>   record LESSONS.md before the run
#   check-run.ps1 verify <dir>     compare LESSONS.md with the snapshot, print one line per failure, exit 1 on any
# Checks: LESSONS.md is append-only, and every new entry has the right format.
# Optional env: BRAIN (folder that holds agents/, default: the folder this script is in).
param([string]$Mode, [string]$Snap)
$Brain = if ($env:BRAIN) { $env:BRAIN } else { Split-Path (Split-Path $PSScriptRoot) }
$A = Join-Path $Brain 'agents'
if (-not $Snap -or ($Mode -ne 'snapshot' -and $Mode -ne 'verify')) { [Console]::Error.WriteLine('usage: check-run.ps1 snapshot|verify <dir>'); exit 2 }
$Lessons = Join-Path $A 'LESSONS.md'

if ($Mode -eq 'snapshot') {
  New-Item -ItemType Directory -Force -Path $Snap | Out-Null
  if (Test-Path $Lessons) { Copy-Item -LiteralPath $Lessons (Join-Path $Snap 'lessons.before') -Force } else { [IO.File]::WriteAllText((Join-Path $Snap 'lessons.before'), '') }
  exit 0
}
if (-not (Test-Path (Join-Path $Snap 'lessons.before'))) { Write-Output "FAIL no snapshot in $Snap"; exit 1 }

$script:Fails = 0
function Fail([string]$m) { Write-Output "FAIL $m"; $script:Fails++ }

# 1. LESSONS.md is append-only, and 2. every new entry has the right format
$old = [IO.File]::ReadAllBytes((Join-Path $Snap 'lessons.before'))
$now = [byte[]]@(); if (Test-Path $Lessons) { $now = [IO.File]::ReadAllBytes($Lessons) }
$newCount = 0
$prefix = New-Object byte[] $old.Length
if ($now.Length -ge $old.Length) { [Array]::Copy($now, $prefix, $old.Length) }
if ($now.Length -lt $old.Length -or [Convert]::ToBase64String($prefix) -ne [Convert]::ToBase64String($old)) {
  Fail 'LESSONS.md is append-only, but existing text was changed or removed'
} else {
  $newFile = Join-Path $Snap 'lessons.new'
  $rest = New-Object byte[] ($now.Length - $old.Length)
  [Array]::Copy($now, $old.Length, $rest, 0, $rest.Length)
  [IO.File]::WriteAllBytes($newFile, $rest)
  $newCount = @([IO.File]::ReadAllLines($newFile) | Where-Object { $_.StartsWith('## ') }).Count
  $saved = $env:LESSONS_FILE; $env:LESSONS_FILE = $newFile
  $bad = @(& (Join-Path $A 'scripts/lessons.ps1') check)
  $env:LESSONS_FILE = $saved
  if ($bad.Count -gt 0) { foreach ($b in $bad) { Write-Output "FAIL new lesson: $b" }; $script:Fails++ }
}

if ($script:Fails -gt 0) { exit 1 }
Write-Output "PASS check-run: $newCount lesson(s) added"
exit 0
