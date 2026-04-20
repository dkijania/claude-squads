---
name: review-fix
description: Process and apply actionable PR review comments. Stage changes without committing.
---

# Review Fix (CLAUDE-driven)

## Use when
A PR has review comments that need to be addressed with code changes.

## Rules
- **NEVER commit.** Only `git add` changed files.
- Keep changes minimal — address exactly what was requested.
- Do not refactor or make unrelated improvements.
- Prefer the reviewer's suggested code if provided (GitHub suggestion blocks).

## Inputs
- List of actionable review comments, each with:
  - File path and line number (if inline)
  - Comment author
  - Comment text (may include suggested code)

## Procedure

### 1) Process each comment
For each actionable comment:

1. Read the file at the referenced location.
2. Understand the surrounding context (read 50 lines around the target).
3. Determine the minimal change that satisfies the comment.
4. If the comment includes a GitHub suggestion block (```suggestion), apply it exactly.
5. Apply the fix using Edit.
6. Stage the file: `git add <file>`

### 2) Verify staged changes
```bash
git diff --cached --stat
git diff --cached
```
Verify each change corresponds to a review comment.

### 3) Run fast checks
- Read `CLAUDE.md` for project check commands.
- Run format checks for affected languages.
- Run build checks for affected languages.
- If checks fail, fix and re-stage (still no commit).

## Output (reply format)
- Comments addressed: (count)
  - For each: comment text, file:line, change description
- Comments skipped: (count, with reason)
- Staged files: (list)
- Fast check results: PASSED | FAILED (details)
