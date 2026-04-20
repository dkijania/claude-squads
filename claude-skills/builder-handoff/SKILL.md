---
name: builder-handoff
description: Prepare a handoff to tester by writing AGENT.md, ensuring checks from CLAUDE.md were run, and pushing the branch.
---

# Builder Handoff (CLAUDE-driven)

## Use when
Implementation is done and ready for testing.

## Hard requirements
- Working tree clean
- Fast checks (per `CLAUDE.md`) executed and passing
- `AGENT.md` updated with Status: READY_FOR_TESTER
- Branch pushed

## Procedure
1. Confirm state:
   - `git status`
   - `git diff`
   - `git log -n 15 --oneline`

2. Ensure checks were run:
   - Invoke `/run-project-checks` for **Fast checks**.
   - If you already ran them in this session, still report them with outcomes.

3. Update `AGENT.md` (repo root) with:
   - Status: READY_FOR_TESTER
   - Goal / acceptance criteria
   - Summary of changes
   - Files touched
   - How to test: copy/paste commands (use from `CLAUDE.md`)
   - CLI usage examples + expected output
   - Edge cases + expected failures
   - TODO for tester (checklist)

4. Push:
   - `git push -u origin HEAD`

## Output (reply format)
- Branch:
- Status: READY_FOR_TESTER
- Checks executed (from CLAUDE.md):
- AGENT.md updated with:
- Notes / risks:
