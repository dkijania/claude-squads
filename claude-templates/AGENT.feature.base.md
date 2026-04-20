# Agent Handoff — Feature

## Status
BUILDER_STARTED

## Lifecycle
- Builder ends with:  READY_FOR_TESTER
- Tester ends with:   READY_FOR_MONITOR
- Monitor ends with:  READY_FOR_REVIEW (when CI green)
- Reviewer ends with: READY_FOR_PR
- Monitor verifies:   CI_GREEN (final check after reviewer approves)

## Source of truth
- Repo conventions + commands are in `CLAUDE.md` (repo root).
- Skills are in `.claude/skills/` (if present).
- This file is the handoff log. Prefer append-only edits inside your role section.

## Role bootstrap
When starting in a role tab, run:
- Builder:  implement the feature described in the Task section
- Tester:   /tester-handoff
- Monitor:  /ci-monitor
- Reviewer: /pr-self-review

## Communication rules
- Agents do not "message" each other.
- All handoff state goes here in this file.
- Prefer **append-only** updates (add new bullets) to avoid merge conflicts.

---

## Task
<!-- TASK_CONTENT_START -->
<!-- TASK_CONTENT_END -->

---

## Builder Notes
<!-- BUILDER_NOTES_START -->
### Plan
- [ ] Understand requirements from Task section
- [ ] Implement changes
- [ ] Run CLAUDE.md fast checks
- [ ] Update Status -> READY_FOR_TESTER

### Changes made
- (files + description)

### Commands executed (append-only)
- (paste commands + results)
<!-- BUILDER_NOTES_END -->

---

## Tester Notes
<!-- TESTER_NOTES_START -->
### Tests added
- (files + what they cover)

### Test results
- (commands + pass/fail)

### Bugs found
- (description + fix applied)
<!-- TESTER_NOTES_END -->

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
- correctness vs task requirements
- tests adequate for new behavior
- no unnecessary churn
- CI is green

### Findings
- Critical:
- Recommended:
- Optional:

### Decision
- READY_FOR_PR | CHANGES_REQUESTED
<!-- REVIEWER_NOTES_END -->
