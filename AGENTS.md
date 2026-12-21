# vayu-linux — Agent & RichPlugin Workflow

- **Repository**: https://github.com/richard15au/vayu-linux
- **Agent Stack**: RichPlugin (Antigravity + OmniRoute), ECC, and Ponytail installed under `.agents/plugins/`.
- **Global OmniRoute Config**: `~/.config/rich-plugin/env` (never read, print, or commit `.env` or credentials).

## Delegation Policy (Heavy Work -> OmniRoute Workers)

You act as the **orchestrator**: plan, delegate, review diffs, run verification checks, and manage git/PRs. Offload heavy implementation, testing, and documentation work to OmniRoute workers.

### Size Rule (`.agents/stack.json`)
- **Do directly**: small changes touching at most 2 files and ~60 lines (one-line fixes, config tweaks, small edits).
- **Delegate to OmniRoute workers**:
  - 3 or more files, or ~80+ changed lines total
  - Test suites and integration/E2E tests (`--role qa`)
  - Independent subtasks on different files run in parallel with `--worktree`
  - Changelog and architecture docs for larger changes (`--role docs`)
- **Never delegate**: security/permission design, data migrations, core architecture decisions, or anything touching secrets.

### Running Workers
```bash
# Feature implementation + unit tests
python3 .agents/plugins/rich-plugin/scripts/omniroute_worker.py --role builder "<task>"

# Integration / E2E tests derived from a spec
python3 .agents/plugins/rich-plugin/scripts/omniroute_worker.py --role qa "<task>"

# Changelog and architecture notes in vault/
python3 .agents/plugins/rich-plugin/scripts/omniroute_worker.py --role docs "<task>"
```

- For long task prompts, write `.agents/logs/task-<n>.md` and pass `@.agents/logs/task-<n>.md`.
- For parallel independent subtasks touching different files, use `--worktree <name>`, then inspect `git diff HEAD...worker/<name>`, squash-merge with `git merge --squash worker/<name>`, and clean up with `git worktree remove .worktrees/<name> && git branch -D worker/<name>`.

### Strike Rule
- A strike is worker exit code `2` or failing verification checks on worker-modified files.
- **1st strike**: revert half-done files if needed and rerun once with the exact error.
- **2nd strike** on the same file: fix it directly as the orchestrator.
- **Exit code `1`** (API/setup error): retry once, then implement directly and note it in the PR.

## Project Vault & Conventions

- `vault/specs/` — human-owned specs (never edit except ticking checkboxes in `## Tasks`).
- `vault/goals/` — project goals (`_template.md`).
- `vault/changelog/` — dated change notes (`YYYY-MM-DD-<spec-name>.md`).
- `vault/architecture/` — architecture notes.
- `.agents/stack.json` — project `typecheck`, `lint`, and `test` commands (update once the project's language/build tooling is chosen).
- Use Conventional Commits on feature branches (`feat/<spec-name>`); never push directly to `main`.
- After implementation, review diff minimality with `ponytail-review`, run all checks in `.agents/stack.json`, open a PR linking the spec and changelog, and auto-merge (`gh pr merge --squash --delete-branch`) once all checks pass.
