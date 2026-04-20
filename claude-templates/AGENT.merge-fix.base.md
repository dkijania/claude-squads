# Agent Handoff — Merge Conflict Fix

## Status
MERGER_STARTED

## Lifecycle
- Merger ends with:   READY_FOR_MONITOR
- Monitor ends with:  READY_FOR_REVIEW (when CI green on all port PRs)
- Reviewer ends with: READY_FOR_PR
- Monitor verifies:   CI_GREEN (final check after reviewer approves)

## Source of truth
- Repo conventions + commands are in `CLAUDE.md` (repo root).
- Skills are in `.claude/skills/` (if present).
- This file is the handoff log. Prefer append-only edits inside your role section.

## Role bootstrap
When starting in a role tab, run:
- Merger:   /merge-conflict-fix
- Monitor:  /ci-monitor
- Reviewer: /pr-self-review

## Mina branch rules
- PRs targeting **master** must merge cleanly with: compatible, develop
- PRs targeting **compatible** must merge cleanly with: develop
- Port branch naming: `<original-branch>_port_<target-short>`
  - Example: `user/feature_port_dev`, `user/feature_port_compat`

---

## Task
<!-- TASK_CONTENT_START -->
### PR with merge conflicts
- Original PR:
- Target branch:
- Conflicting branches:

### Definition of done
- Port PRs created for each conflicting branch
- All port PRs pass CI (except changelog)
- Conflict resolutions are minimal and correct
<!-- TASK_CONTENT_END -->

---

## Merger Notes
<!-- MERGER_NOTES_START -->
### Port PRs created
| Target branch | Port branch | Port PR | Status |
|--------------|-------------|---------|--------|

### Conflict Log (append-only)
- file:
  - conflict cause:
  - resolution decision:
  - why:

### Commands executed (append-only)
- (paste commands + results)
<!-- MERGER_NOTES_END -->

---

## Monitor Notes
<!-- MONITOR_NOTES_START -->
### CI runs (per port PR)
| Port PR | Run | Trigger | Result | Notes |
|---------|-----|---------|--------|-------|

### Final check results
- (pass/fail summary per port PR)
<!-- MONITOR_NOTES_END -->

---

## Reviewer Notes
<!-- REVIEWER_NOTES_START -->
### Review checklist
- conflict resolutions preserve original PR intent
- no unrelated changes introduced
- port PRs target correct branches
- CI is green on all port PRs

### Findings
- Critical:
- Recommended:
- Optional:

### Decision
- READY_FOR_PR | CHANGES_REQUESTED
<!-- REVIEWER_NOTES_END -->
