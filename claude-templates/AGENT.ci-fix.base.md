# Agent Handoff — CI Failure Fix

## Status
FIXER_STARTED

## Lifecycle
- Fixer ends with:   READY_FOR_MONITOR
- Monitor ends with: READY_FOR_REVIEW (when CI green, or NEEDS_MORE_FIXES)
- Reviewer ends with: READY_FOR_PR
- Monitor verifies:   CI_GREEN (final check after reviewer approves)

## Source of truth
- Repo conventions + commands are in `CLAUDE.md` (repo root).
- CI failure patterns in `README-ci-failures.md` (repo root).
- Skills are in `.claude/skills/` (if present).
- This file is the handoff log. Prefer append-only edits inside your role section.

## Role bootstrap
When starting in a role tab, run:
- Fixer:    /ci-fix
- Monitor:  /ci-monitor
- Reviewer: /pr-self-review

## Rules
- Always ignore `changelog` job failures.
- Keep fixes minimal — only fix what's needed for CI to pass.
- Do not refactor or "improve" code while fixing CI.
- Retry flaky failures before assuming they need code fixes (max 2 retries).

---

## Task
<!-- TASK_CONTENT_START -->
### CI failure to fix
- PR:
- Build URL:
- Target branch:

### Definition of done
- All CI jobs pass (except changelog)
- Fixes are minimal and focused
- No unrelated changes introduced
<!-- TASK_CONTENT_END -->

---

## Fixer Notes
<!-- FIXER_NOTES_START -->
### Failures found
| Job | Type | Root cause | Fix |
|-----|------|-----------|-----|

### Changes made
- (files + description)

### Commands executed (append-only)
- (paste commands + results)
<!-- FIXER_NOTES_END -->

---

## Monitor Notes
<!-- MONITOR_NOTES_START -->
### CI runs
| Run | Trigger | Result | Notes |
|-----|---------|--------|-------|

### Final check results
- (pass/fail summary)
<!-- MONITOR_NOTES_END -->

---

## Reviewer Notes
<!-- REVIEWER_NOTES_START -->
### Review checklist
- fixes are minimal and targeted
- no unrelated changes
- CI is green

### Findings
- Critical:
- Recommended:
- Optional:

### Decision
- READY_FOR_PR | CHANGES_REQUESTED
<!-- REVIEWER_NOTES_END -->
