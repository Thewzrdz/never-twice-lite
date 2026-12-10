#!/usr/bin/env bash
# Stand-in agent for the tests (used through AGENT_CMD). It writes the blurb the task asks for.
# It writes the price as USD only when the demo lesson is in the prompt, so the demo can end PROOF: PASS.
# STUB_EXTRA, when set, is written into the blurb as is (the tests use it for control characters).
set -u
out=$(sed -n 's/^- Output file: //p' "$TASK" | tr -d '\r' | head -n 1)
amt=$(sed -n 's/.*Price: \$\([0-9][0-9]*\).*/\1/p' "$TASK" | head -n 1)
# shellcheck disable=SC2016 # a literal dollar sign is meant
if grep -q 'never \$48' "$PROMPT_FILE"; then price="USD $amt"; else price="\$$amt"; fi
printf 'Crisp apples from the orchard. %sPrice: %s.\n' "${STUB_EXTRA:-}" "$price" > "$BRAIN/$out"
