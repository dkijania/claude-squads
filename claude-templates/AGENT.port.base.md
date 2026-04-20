# Agent Handoff — Port Old PR

## Status
BUILDER_STARTED

## Lifecycle
- Builder ends with:  READY_FOR_MONITOR
- Monitor ends with:  READY_FOR_REVIEW (when CI green)
- Reviewer ends with: READY_FOR_PR
- Monitor verifies:   CI_GREEN (final check after reviewer approves)

## Source of truth
- Repo conventions + commands are in `CLAUDE.md` (repo root).
- Skills are in `.claude/skills/` (if present).
- This file is the handoff log. Prefer append-only edits inside your role section.

## Role bootstrap
When starting in a role tab, run:
- Builder:  /port-old-pr
- Monitor:  /ci-monitor
- Reviewer: /pr-self-review

---

## Porting scope
Rules:
- Prefer *mechanical porting* (no refactors unless required for compile/test).
- Minimize unrelated churn (formatting-only changes should be avoided unless required).
- Record every non-trivial conflict resolution decision.

---

## Task
<!-- TASK_CONTENT_START -->
### PR to port
- URL:
- Old ref/branch/commit range:
- Target mainline (e.g. origin/main):

### Definition of done
- Rebases/cherry-picks cleanly on top of target mainline
- Conflicts resolved with minimal semantic drift
- CLAUDE.md checks executed (fast; full if required)
- Formatting/lint targets (if required by CLAUDE.md)
- Self-review complete
<!-- TASK_CONTENT_END -->

---

## Builder Notes
<!-- BUILDER_NOTES_START -->
### Plan
- [ ] Fetch latest target mainline
- [ ] Rebase/cherry-pick old changes
- [ ] Resolve conflicts (record decisions)
- [ ] Run CLAUDE.md fast checks
- [ ] Update Status -> READY_FOR_REVIEW

### Conflict Log (append-only)
- file:
  - conflict cause:
  - resolution decision:
  - why:

### Commands executed (append-only)
- (paste commands + results)
<!-- BUILDER_NOTES_END -->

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
- correctness vs original PR intent
- compatibility with current mainline
- tests adequate for the ported behavior
- avoids unnecessary churn

### Findings
- Critical:
- Recommended:
- Optional:

### Decision
- READY_FOR_PR | CHANGES_REQUESTED
<!-- REVIEWER_NOTES_END -->
