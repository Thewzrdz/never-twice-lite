# Stand-in agent for the tests (used through AGENT_CMD). It writes the blurb the task asks for.
# It writes the price as USD only when the demo lesson is in the prompt, so the demo can end PROOF: PASS.
# $env:STUB_EXTRA, when set, is written into the blurb as is (the tests use it for control characters).
$t = [IO.File]::ReadAllText($env:TASK)
$out = [regex]::Match($t, '(?m)^- Output file: (.+?)\r?$').Groups[1].Value
$amt = [regex]::Match($t, 'Price: \$([0-9]+)').Groups[1].Value
$price = if ([IO.File]::ReadAllText($env:PROMPT_FILE).Contains('never $48')) { "USD $amt" } else { '$' + $amt }
[IO.File]::WriteAllText((Join-Path $env:BRAIN $out), "Crisp apples from the orchard. $($env:STUB_EXTRA)Price: $price.`n")
