---
name: tester-handoff
description: Merge builder branch, run checks from CLAUDE.md, add missing tests, and update AGENT.md to READY_FOR_REVIEW.
---

# Tester Takeover (CLAUDE-driven)

## Use when
Builder handed off via AGENT.md.

## Procedure
1. Read `AGENT.md` and restate:
   - goal, acceptance criteria, edge cases
   - builder branch name

2. Integrate builder work:
   - `git fetch origin`
   - Merge (or rebase) builder branch into tester branch.

3. Run checks:
   - Use `/run-project-checks` for **Fast checks**.
   - Also run **Full checks** if available and reasonable.

4. Add tests:
   - Cover main behavior + negative cases from AGENT.md.

5. Update `AGENT.md`:
   - Status: READY_FOR_REVIEW
   - Tests added (files)
   - Commands run + results
   - Bugs found & fixes
   - Remaining risks

6. Push:
   - `git push -u origin HEAD`

## Output (reply format)
- Status: READY_FOR_REVIEW
- Merged:
- Tests added/changed:
- Checks executed (from CLAUDE.md):
- Issues found & fixed:
- Remaining concerns:
