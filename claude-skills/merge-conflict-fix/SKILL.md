---
name: merge-conflict-fix
description: Resolve merge conflicts blocking a PR from merging in Mina's multi-branch CI. Creates port branches to the conflicting target branches.
---

# Merge Conflict Fix (CLAUDE-driven)

## Use when
A PR is blocked from merging because Buildkite's merge-cleanly check fails against one or more mainline branches.

## Mina branch hierarchy
- PRs targeting **master** must merge cleanly with: compatible, develop
- PRs targeting **compatible** must merge cleanly with: develop
- PRs targeting **develop**: usually no cross-branch conflicts

## Inputs (from AGENT.md Task section)
- Original PR (number/URL)
- Which branch(es) have conflicts (e.g., develop, compatible)

## Procedure

### 1) Identify conflicts
- Read the original PR to understand what it changes.
- `gh pr checks <PR> --repo MinaProtocol/mina --json name,state,bucket` — look for merge-cleanly failures.
- For each conflicting branch, verify:
  ```
  git fetch origin
  git merge-tree $(git merge-base origin/<target> HEAD) HEAD origin/<target>
  ```
  or attempt a test merge to see the actual conflicts.

### 2) For each conflicting branch, create a port branch
Naming convention: `<original-branch>_port_<target-short>`
Example: if original branch is `user/new_feature` and conflicts with develop:
- `user/new_feature_port_dev`

Steps:
- `git fetch origin <conflicting-branch>`
- `git checkout -b <port-branch> origin/<conflicting-branch>`
- `git merge origin/<original-pr-branch>` (or cherry-pick if cleaner)
- Resolve conflicts:
  - Prefer the original PR's intent where possible.
  - For structural conflicts (moved files, renamed modules), follow the target branch's structure.
  - Record every conflict resolution decision.
- Run `/run-project-checks` for **Fast checks**.

### 3) Push and create PR for each port branch
- `git push -u origin <port-branch>`
- Create a new PR targeting the conflicting branch:
  ```
  gh pr create --base <conflicting-branch> \
    --title "Port: <original-pr-title> (to <target>)" \
    --body "Port of #<original-pr-number> to <target> to resolve merge conflicts.

  Original PR: <original-pr-url>"
  ```
- Comment `!ci-build-me` on the new PR to trigger CI.

### 4) Update AGENT.md
- Status: READY_FOR_MONITOR
- List of port PRs created (with URLs).
- Conflict resolution log.
- Commands executed + results.

## Output (reply format)
- Original PR:
- Conflicting branches:
- Port PRs created:
- Conflict resolutions:
- Status: READY_FOR_MONITOR
