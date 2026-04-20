---
name: ci-fix
description: Analyze Buildkite CI failures for a PR, identify root causes, check out the branch, and fix the failing jobs.
---

# CI Failure Fixer (CLAUDE-driven)

## Use when
A Buildkite CI build is failing for a PR and the failures need diagnosis and fixing.

## Inputs (from TASK.md or AGENT.md Task section)
- PR number or URL
- Build URL (optional, will be discovered from PR if missing)
- Target repo (default: MinaProtocol/mina)

## Ignored failures
- `changelog` job failures — always ignore these, they are not blocking.

## Procedure

### 1) Discover failures
- `gh pr checks <PR> --repo MinaProtocol/mina --json name,state,link,bucket`
- Filter for `bucket == "fail"`, ignore any job named `changelog` or containing `changelog`.
- List all failing jobs with their names and links.
- Read `README-ci-failures.md` in repo root for known failure patterns.

### 2) Analyze each failure
- For each failing job, retrieve the Buildkite log if possible via the link.
- Identify whether the failure is:
  - **Code-related**: build error, test failure, lint failure caused by PR changes
  - **Flaky**: known intermittent failure (timeouts, network issues)
  - **Environment**: Docker image mismatch, missing dependencies
- Focus on code-related failures that are caused by the PR's changes.

### 3) Understand the PR changes
- `gh pr diff <PR> --repo MinaProtocol/mina` to see what changed.
- Correlate failing jobs with changed files using `CLAUDE.md` project structure.
- Identify which changes likely caused which failures.

### 4) Fix the failures
- Work on the PR's branch directly.
- For build failures: fix compilation errors, missing imports, type mismatches.
- For test failures: fix broken tests or update expectations.
- For lint/format failures: run `make reformat-diff` or fix lint issues.
- Keep fixes minimal and focused — only fix what's needed for CI to pass.

### 5) Run local checks
- Use `/run-project-checks` for **Fast checks** at minimum.
- If the fix touches OCaml code, use `/ocaml-test-enforcer`.

### 6) Update AGENT.md
- Status: READY_FOR_MONITOR
- List of failures found and fixes applied.
- Commands executed + results.
- Any flaky/environment failures that need manual retry.

### 7) Commit and push
- Commit with a clear message describing what CI failures were fixed.
- `git push origin HEAD`

## Output (reply format)
- Branch:
- Failures analyzed:
- Fixes applied:
- Flaky/skipped failures:
- Status: READY_FOR_MONITOR
