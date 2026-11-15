# LESSONS

Append-only. Newest at the bottom. One rule per entry.
Format: ## YYYY-MM-DD | area | one-line rule
Then a Why: line and a How to apply: line.
An area is lowercase letters, digits and hyphens, for example: tasks, email, web, client-copy.

Add entries with agents/scripts/lessons.sh (or lessons.ps1), not by hand.
The wrapper puts the last 50 entries, plus every entry in the task's area, into the prompt of each run.

## 2000-01-01 | tasks | Verify the file exists before you report it as written
Why: an agent once reported success on a write that failed silently.
How to apply: after any write, read the file back or list the folder, and quote the result in your final summary.
