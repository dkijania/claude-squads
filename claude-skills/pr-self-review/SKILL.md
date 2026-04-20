---
name: pr-self-review
description: Critical diff review and readiness assessment. Uses CLAUDE.md conventions and AGENT.md acceptance criteria.
---

# PR Self Review (CLAUDE-driven)

## Use when
Before opening the PR or as reviewer agent.

## Procedure
1. Read `CLAUDE.md` for conventions (especially CLI/testing rules).
2. Read `AGENT.md` for acceptance criteria and test evidence.
3. Review diff:
   - correctness, edge cases, error handling
   - CLI UX: naming, help text, exit codes, output stability
   - compatibility concerns
   - perf/logging noise
   - tests: adequacy, negative cases

4. Decide:
   - READY_FOR_PR or CHANGES_REQUESTED
5. Update `AGENT.md` with `## Reviewer Notes` and the decision.

## Output (reply format)
- Status: READY_FOR_PR | CHANGES_REQUESTED
- Critical issues:
- Recommended improvements:
- Optional polish:
- Missing tests/cases:
- Follow-ups:
