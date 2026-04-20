---
name: ocaml-test-enforcer
description: Ensure OCaml changes have appropriate tests and that project-defined checks from CLAUDE.md are executed with evidence.
---

# OCaml Test Enforcer (CLAUDE-driven)

## Use when
Any `.ml/.mli` changes are introduced or user-facing behavior changes (especially CLI).

## Rules
- Tests are required for behavior changes unless explicitly impossible.
- Checks must use `CLAUDE.md` command lists.
- Completion requires evidence: commands run + pass/fail.

## Procedure
1. Identify changed files:
   - `git diff --name-only`
   - Summarize which modules changed and what behavior changed.

2. Determine testing strategy:
   - Unit tests for pure logic
   - Integration / CLI tests for command behavior
   - Negative tests for failure modes

3. Add or update tests.

4. Run project-defined checks:
   - Use `/run-project-checks` with **Fast checks**.
   - If the change is risky or touches core components, also run **Full checks**.

5. Record evidence in the response (and optionally in `AGENT.md`).

## Output format
- Files changed:
- Tests added/modified:
- Checks:
  - Fast checks: (commands + results)
  - Full checks (if run): (commands + results)
- Remaining risks / missing coverage:
