# lessons.ps1: Windows PowerShell version of lessons.sh, same commands.
#   lessons.ps1 --last N                       print the last N entries
#   lessons.ps1 --area AREA                    print every entry in AREA
#   lessons.ps1 --prompt [AREA]                last 50 entries plus every AREA entry (used by run-job.ps1)
#   lessons.ps1 add AREA "RULE" "WHY" "HOW"    append one dated entry in the right format
#   lessons.ps1 recurring                      areas and rules seen 3 or more times
#   lessons.ps1 check                          exit 1 if any entry breaks the format
# Optional env: BRAIN (vault path, default: the vault this script is in), LESSONS_FILE, LESSON_DATE (yyyy-MM-dd, for testing).
$Brain = if ($env:BRAIN) { $env:BRAIN } else { Split-Path (Split-Path $PSScriptRoot) }
$F = if ($env:LESSONS_FILE) { $env:LESSONS_FILE } else { Join-Path $Brain 'agents/LESSONS.md' }
$Utf8 = New-Object System.Text.UTF8Encoding $false
function Fail([string]$Msg, [int]$Code) { [Console]::Error.WriteLine("lessons.ps1: $Msg"); exit $Code }
# control characters other than tab; check prints them as ? so a bad entry cannot send escape sequences to the terminal
$Ctrl = '[\x00-\x08\x0A-\x1F\x7F]'
function Clean([string]$s) { return ($s -replace $Ctrl, '?') }
if ($args.Count -lt 1) { Fail 'usage: lessons.ps1 --last N | --area AREA | --prompt [AREA] | add AREA RULE WHY HOW | recurring | check' 2 }
if (-not (Test-Path -LiteralPath $F)) { Fail "$F not found" 1 }

function Get-Entries {
  $list = New-Object System.Collections.ArrayList
  $cur = $null
  foreach ($line in [IO.File]::ReadAllLines($F)) {
    if ($line.StartsWith('## ')) {
      $parts = $line -split '\|'
      $area = ''; if ($parts.Count -ge 2) { $area = $parts[1].Trim().ToLower() }
      $cur = [pscustomobject]@{ Head = $line; Area = $area; Lines = (New-Object System.Collections.ArrayList) }
      [void]$list.Add($cur)
    }
    if ($cur) { [void]$cur.Lines.Add($line) }
  }
  return ,$list
}
function Show-Entry($e) {
  $l = @($e.Lines)
  $n = $l.Count; while ($n -gt 0 -and $l[$n - 1].Trim() -eq '') { $n-- }
  for ($i = 0; $i -lt $n; $i++) { Write-Output $l[$i] }
  Write-Output ''
}

switch ($args[0]) {
  '--last' {
    $n = 50; if ($args.Count -ge 2) { $n = [int]$args[1] }
    $e = Get-Entries; $start = [Math]::Max(0, $e.Count - $n)
    for ($i = $start; $i -lt $e.Count; $i++) { Show-Entry $e[$i] }
  }
  '--area' {
    if ($args.Count -lt 2) { Fail 'usage: lessons.ps1 --area AREA' 2 }
    $want = $args[1].ToLower()
    foreach ($x in (Get-Entries)) { if ($x.Area -eq $want) { Show-Entry $x } }
  }
  '--prompt' {
    $want = ''; if ($args.Count -ge 2) { $want = $args[1].ToLower() }
    $e = Get-Entries
    for ($i = 0; $i -lt $e.Count; $i++) {
      if ($i -ge $e.Count - 50 -or ($want -ne '' -and $e[$i].Area -eq $want)) { Show-Entry $e[$i] }
    }
  }
  'add' {
    if ($args.Count -ne 5) { Fail 'usage: lessons.ps1 add AREA "RULE" "WHY" "HOW"' 2 }
    $area = $args[1]; $rule = $args[2]; $why = $args[3]; $how = $args[4]
    if ($area -cnotmatch '^[a-z0-9][a-z0-9-]*\z') { Fail 'area must be lowercase letters, digits and hyphens' 2 }
    foreach ($v in @($rule, $why, $how)) {
      if ([string]::IsNullOrWhiteSpace($v)) { Fail 'rule, why and how must not be empty' 2 }
      if ($v -match $Ctrl) { Fail 'each field must be one line, with no control characters' 2 }
    }
    if ($rule.Contains('|')) { Fail 'the rule must not contain |' 2 }
    $day = if ($env:LESSON_DATE) { $env:LESSON_DATE } else { Get-Date -Format 'yyyy-MM-dd' }
    $text = [IO.File]::ReadAllText($F)
    $pre = ''; if ($text.Length -gt 0 -and -not $text.EndsWith("`n")) { $pre = "`n" }
    [IO.File]::AppendAllText($F, "$pre`n## $day | $area | $rule`nWhy: $why`nHow to apply: $how`n", $Utf8)
    Write-Output "added: ## $day | $area | $rule"
  }
  'recurring' {
    $areas = @{}; $rules = @{}; $text = @{}
    foreach ($x in (Get-Entries)) {
      if ($x.Head -notmatch '^## \d') { continue }
      $areas[$x.Area] = 1 + [int]$areas[$x.Area]
      $r = ($x.Head -replace '^[^|]*\|[^|]*\|', '').Trim()
      $k = (($r.ToLower() -replace '[^a-z0-9 ]', '') -replace ' +', ' ')
      $rules[$k] = 1 + [int]$rules[$k]; $text[$k] = $r
    }
    $out = @()
    foreach ($a in $areas.Keys) { if ($areas[$a] -ge 3) { $out += "AREA ${a}: $($areas[$a]) entries (look for one cause)" } }
    foreach ($k in $rules.Keys) { if ($rules[$k] -ge 3) { $out += "RULE x$($rules[$k]): $($text[$k]) (consider a stronger rule)" } }
    if ($out.Count -eq 0) { Write-Output 'No area or rule appears 3 or more times.' } else { $out | Sort-Object | Write-Output }
  }
  'check' {
    $bad = 0
    foreach ($x in (Get-Entries)) {
      $body = @($x.Lines)
      if ($x.Head -cnotmatch '^## \d{4}-\d{2}-\d{2} \| [a-z0-9][a-z0-9-]* \| [^|]+$') { Write-Output "bad heading: $(Clean $x.Head)"; $bad = 1 }
      elseif (-not ($body | Where-Object { $_ -cmatch '^Why: .' })) { Write-Output "missing Why: line: $(Clean $x.Head)"; $bad = 1 }
      elseif (-not ($body | Where-Object { $_ -cmatch '^How to apply: .' })) { Write-Output "missing How to apply: line: $(Clean $x.Head)"; $bad = 1 }
    }
    # ReadAllLines also splits at a lone carriage return, so read the raw text to find one
    $n = 0
    foreach ($ln in ([IO.File]::ReadAllText($F) -replace "`r`n", "`n").Split("`n")) {
      $n++
      if ($ln -match '[\x00-\x08\x0B-\x1F\x7F]') { Write-Output "control character in line ${n}: $(Clean $ln)"; $bad = 1 }
    }
    exit $bad
  }
  default { Fail 'usage: lessons.ps1 --last N | --area AREA | --prompt [AREA] | add AREA RULE WHY HOW | recurring | check' 2 }
}
exit 0
