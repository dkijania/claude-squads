---
name: port-old-pr
description: Port an old PR/branch onto the newest mainline: rebase, resolve conflicts, run CLAUDE.md checks, and produce a clean handoff + review notes.
---

# Port old PR onto mainline (CLAUDE-driven)

## Use when
You need to resurrect/port an old PR so it applies cleanly to the newest mainline branch.

## Inputs (from TASK.md or AGENT.md Task section)
- Old PR reference: (URL + branch/ref + commit range if known)
- Target mainline ref: (e.g. origin/main or origin/develop)
- Definition of done: what behavior/tests must pass

## Safety rules
- Keep changes minimal; do not refactor during porting unless required to resolve conflicts.
- Prefer mechanical conflict resolution over redesign.
- Record any semantic changes you had to make (API changes, renames, moved files).
- Never claim success without running CLAUDE.md checks and reporting results.

## Procedure

### 1) Sync mainline
- `git fetch origin --prune`
- Ensure target mainline ref is up to date (e.g. `origin/main`).

### 2) Prepare port branch
- Create a new local branch dedicated to the port:
  - naming: `ai/port/<short-name>` or `ai/<team>/builder`
- Ensure working tree clean: `git status`

### 3) Bring in old PR commits
Choose one approach (prefer rebase):
A) If you have the old branch:
- `git fetch origin <old-branch>:refs/remotes/origin/<old-branch>` (or fetch from fork remote)
- `git rebase --rebase-merges <target-mainline> <old-branch>`

B) If you only have commit SHAs:
- `git cherry-pick <sha1>..<shaN>` onto a branch based on target mainline
- If conflicts arise, resolve and continue.

### 4) Resolve conflicts
For each conflict:
- Identify intent of the old change.
- Locate the new equivalent codepath on mainline.
- Apply the minimal equivalent modification.
- If a file/module moved/renamed:
  - follow new structure from `CLAUDE.md` and nearby code.
- After each conflict batch:
  - `git status`
  - `git diff` (review the resolution)
  - continue rebase/cherry-pick.

### 5) Build + test (CLAUDE.md)
- Run `/run-project-checks` for **Fast checks**.
- If the change is non-trivial, run **Full checks**.
- If OCaml code changed or CLI changed, run `/ocaml-test-enforcer` (it will rely on CLAUDE.md).

### 6) Update AGENT.md
Update the following sections:
- Status: set to `READY_FOR_REVIEW` (or `READY_FOR_TESTER` if you want a tester pass)
- Summary of what was ported (commits/PR)
- Conflicts encountered and how resolved
- Any required semantic changes (API/behavior)
- Commands executed (from CLAUDE.md) + pass/fail
- Remaining risks / TODOs

### 7) Final cleanup
- Ensure no accidental whitespace-only or formatting churn.
- Ensure commits are clean:
  - If you ended up with messy intermediate commits, squash them:
    `git reset --soft <base-commit> && git commit -m "Port: <description>"`
    Or use fixup commits: `git commit --fixup=<sha>` then `git rebase --autosquash <base>`
- Push branch: `git push -u origin HEAD`

## Output (reply format)
- Port branch:
- Target mainline:
- Old PR reference:
- Conflict summary:
- Commands run (from CLAUDE.md):
- Result:
- Remaining risks / follow-ups:
