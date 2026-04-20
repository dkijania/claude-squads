---
name: run-project-checks
description: Run project checks by reading CLAUDE.md and executing the specified command lists (Fast checks / Full checks / Lint / Format).
---

# Run Project Checks (CLAUDE-driven)

## Use when
You need to build/test/lint/format according to repository conventions.

## Rules
- Prefer commands explicitly listed in `CLAUDE.md`.
- Do NOT invent commands if `CLAUDE.md` specifies them.
- If `CLAUDE.md` is missing the needed section, use safe defaults and document what you assumed.

## Procedure
1. Open `CLAUDE.md` in the repo root and locate `## Commands`.
2. Choose the requested category:
   - Fast checks
   - Full checks
   - Lint
   - Format

3. Execute the commands exactly as listed (in order).
4. If a command fails:
   - stop and analyze
   - fix the issue
   - re-run the failing command(s)

## Fallback defaults (only if CLAUDE.md doesn’t define them)
- Fast checks:
  - `dune build`
  - `dune runtest`
- Full checks:
  - `dune build @all`
  - `dune runtest`
- Lint/Format: none (report missing)

## Output format
- Category:
- Commands executed:
- Results:
- Notes (any missing sections or assumptions):
