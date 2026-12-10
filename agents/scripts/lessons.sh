#!/usr/bin/env bash
# lessons.sh: read and add entries in agents/LESSONS.md without breaking the format.
#   lessons.sh --last N                       print the last N entries
#   lessons.sh --area AREA                    print every entry in AREA
#   lessons.sh --prompt [AREA]                last 50 entries plus every AREA entry, no duplicates (used by run-job.sh)
#   lessons.sh add AREA "RULE" "WHY" "HOW"    append one dated entry in the right format
#   lessons.sh recurring                      areas and rules seen 3 or more times (promotion candidates)
#   lessons.sh check                          exit 1 if any entry breaks the format
# Optional env: BRAIN (vault path, default: the vault this script is in), LESSONS_FILE (file to use instead of $BRAIN/agents/LESSONS.md).
set -u
BRAIN="${BRAIN:-$(cd "$(dirname "$0")/../.." && pwd)}"
F="${LESSONS_FILE:-$BRAIN/agents/LESSONS.md}"
usage() { sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
# has_ctrl TEXT: true when TEXT has a line break or another control character (tab is allowed)
has_ctrl() { [ "$(printf '%s' "$1" | LC_ALL=C tr -d '\001-\010\012-\037\177')" != "$1" ]; }
[ $# -ge 1 ] || usage
[ -f "$F" ] || { echo "lessons.sh: $F not found" >&2; exit 1; }

# Print selected entries. An entry starts at a line beginning "## " and runs to the next one.
# mode: last (arg = N), area (arg = area), prompt (arg = area or empty)
select_entries() {
  awk -v mode="$1" -v arg="$2" '
    function trim(s) { gsub(/^[ \t]+|[ \t\r]+$/, "", s); return s }
    /^## / { n++; split($0, p, "|"); area[n] = tolower(trim(p[2])) }
    n > 0 { e[n] = e[n] $0 "\n" }
    END {
      want = tolower(arg)
      for (i = 1; i <= n; i++) {
        keep = 0
        if (mode == "last" && i > n - arg) keep = 1
        if (mode == "area" && area[i] == want) keep = 1
        if (mode == "prompt" && (i > n - 50 || (want != "" && area[i] == want))) keep = 1
        if (keep) { s = e[i]; sub(/\n+$/, "\n", s); printf "%s\n", s }
      }
    }' "$F"
}

case "$1" in
  --last)
    N="${2:-50}"; case "$N" in ''|*[!0-9]*) usage;; esac
    select_entries last "$N" ;;
  --area)
    [ $# -ge 2 ] || usage
    select_entries area "$2" ;;
  --prompt)
    select_entries prompt "${2:-}" ;;
  add)
    [ $# -eq 5 ] || usage
    AREA="$2"; RULE="$3"; WHY="$4"; HOW="$5"
    case "$AREA" in ''|-*|*[!a-z0-9-]*) echo "lessons.sh: area must be lowercase letters, digits and hyphens" >&2; exit 2;; esac
    for V in "$RULE" "$WHY" "$HOW"; do
      [ -n "$V" ] || { echo "lessons.sh: rule, why and how must not be empty" >&2; exit 2; }
      if has_ctrl "$V"; then echo "lessons.sh: each field must be one line, with no control characters" >&2; exit 2; fi
    done
    case "$RULE" in *"|"*) echo "lessons.sh: the rule must not contain |" >&2; exit 2;; esac
    DAY="${LESSON_DATE:-$(date +%F)}"
    [ -n "$(tail -c 1 "$F")" ] && echo >> "$F"
    printf '\n## %s | %s | %s\nWhy: %s\nHow to apply: %s\n' "$DAY" "$AREA" "$RULE" "$WHY" "$HOW" >> "$F"
    echo "added: ## $DAY | $AREA | $RULE" ;;
  recurring)
    awk '
      function trim(s) { gsub(/^[ \t]+|[ \t\r]+$/, "", s); return s }
      /^## [0-9]/ {
        split($0, p, "|"); a = tolower(trim(p[2])); r = $0; sub(/^[^|]*\|[^|]*\|/, "", r); r = trim(r)
        k = tolower(r); gsub(/[^a-z0-9 ]/, "", k); gsub(/ +/, " ", k)
        ac[a]++; rc[k]++; rt[k] = r
      }
      END {
        for (a in ac) if (ac[a] >= 3) { printf "AREA %s: %d entries (look for one cause)\n", a, ac[a]; found = 1 }
        for (k in rc) if (rc[k] >= 3) { printf "RULE x%d: %s (consider a stronger rule)\n", rc[k], rt[k]; found = 1 }
        if (!found) print "No area or rule appears 3 or more times."
      }' "$F" | sort ;;
  check)
    # Lines are printed with control characters replaced by ?, so a bad entry cannot send escape sequences to the terminal.
    LC_ALL=C awk '
      function clean(s) { gsub(/[\001-\010\013-\037\177]/, "?", s); return s }
      function flush() {
        if (h == "") return
        if (h !~ /^## [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] \| [a-z0-9][a-z0-9-]* \| [^|]+$/) { print "bad heading: " clean(h); bad = 1 }
        else if (!w) { print "missing Why: line: " clean(h); bad = 1 }
        else if (!o) { print "missing How to apply: line: " clean(h); bad = 1 }
      }
      { sub(/\r$/, "") }
      /[\001-\010\013-\037\177]/ { print "control character in line " NR ": " clean($0); bad = 1 }
      /^## / { flush(); h = $0; w = 0; o = 0; next }
      /^Why: ./ { w = 1 }
      /^How to apply: ./ { o = 1 }
      END { flush(); exit bad }' "$F" ;;
  *) usage ;;
esac
