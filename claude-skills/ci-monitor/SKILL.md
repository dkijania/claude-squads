---
name: ci-monitor
description: Trigger CI builds on a PR, monitor progress, and ensure all checks pass. Retry flaky failures.
---

# CI Monitor (CLAUDE-driven)

## Use when
Fixes have been pushed and CI needs to be triggered and monitored.

## Inputs (from AGENT.md)
- PR number or URL
- List of failures that were fixed (from fixer)
- Any known flaky failures to watch for

## Ignored failures
- `changelog` job failures — always ignore these.

## Procedure

### 1) Read handoff
- Read AGENT.md for the fixer's notes: what was fixed, what's flaky, what to watch.

### 2) Trigger CI
- Comment on the PR to trigger CI:
  - `gh pr comment <PR> --repo MinaProtocol/mina --body '!ci-build-me'`
  - If a wider CI run is needed (noted by fixer): use `!ci-nightly-me` instead.
- Verify the comment was posted.

### 3) Monitor build
- Poll checks periodically (every 60 seconds):
  - `gh pr checks <PR> --repo MinaProtocol/mina --json name,state,bucket`
- Report status updates in the conversation.
- Continue until all checks resolve (pass/fail/skip).

### 4) Evaluate results
- If all relevant checks pass (ignoring changelog): SUCCESS.
- If previously-fixed jobs now pass but new/different jobs fail:
  - Analyze whether new failures are related to the fix or pre-existing.
  - Update AGENT.md with findings.
- If same jobs still fail:
  - Check if it's a flaky retry situation.
  - If flaky: trigger another `!ci-build-me` (max 2 retries).
  - If persistent: update AGENT.md with NEEDS_MORE_FIXES and details.

### 5) Update AGENT.md
- Status: CI_GREEN (all pass) or NEEDS_MORE_FIXES (still failing)
- Final check results summary.
- Number of CI runs triggered.
- Any remaining concerns.

### 6) Set status
- If CI_GREEN and current Status is READY_FOR_MONITOR: set Status to READY_FOR_REVIEW.
- After reviewer sets READY_FOR_PR: poll CI one final time to confirm still green, then set CI_GREEN.

## Output (reply format)
- PR:
- CI runs triggered:
- Final status:
- Checks summary (pass/fail):
- Status: READY_FOR_REVIEW | NEEDS_MORE_FIXES
