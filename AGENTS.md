# Agent Instructions — `my-codemasti-server`

## Git Branching & Pull Request Rules

1. **Always target `dev` first — never open PRs directly to `main`.**
   - Branch all feature, fix, chore, and docs work from `dev` (after fetching latest `origin/dev`).
   - Always create Pull Requests with `--base dev`.
   - Never create a feature/fix/chore PR directly against `main` unless the user explicitly asks to promote `dev` → `main` after testing.
2. **Promoting to `main`:**
   - Only promote changes from `dev` → `main` once they have been tested on the dev server (`https://dev.server.codemasti.com`).
   - Remember that any merge/push to `main` automatically triggers production deployment (`.github/workflows/prod-server-deploy.yml`).
3. **Keeping `dev` and `main` in sync (avoid merge-commit loops):**
   - Do **not** sync `main` → `dev` using a GitHub PR with "Create a merge commit" (that creates an extra merge commit on `dev` and puts `dev` artificially ahead of `main`).
   - If `main` ever advances ahead of `dev`, fast-forward or align `dev` directly to `origin/main` (e.g., `git checkout dev && git merge --ff-only origin/main && git push origin dev`, or `git reset --hard origin/main && git push --force-with-lease origin dev` when `dev` has no unmerged changes).

## Coding Style & Installed Skills (Ponytail)

This repository includes the **Ponytail** ruleset (`.agents/rules/ponytail.md`) and skills under `.agents/skills/`. Always check and follow the relevant skill before coding, reviewing, or auditing:

- **Default coding rules:** Read and follow [`.agents/rules/ponytail.md`](.agents/rules/ponytail.md) — favor the smallest complete change, reuse existing codebase helpers/patterns, avoid speculative abstractions, and leave a concise check for non-trivial logic without cutting validation or security.
- **Available skills in `.agents/skills/`:**

| Skill | Path | When to Use |
|---|---|---|
| `ponytail` | [`.agents/skills/ponytail/SKILL.md`](.agents/skills/ponytail/SKILL.md) | Any coding, bug-fix, refactor, or dependency choice task (YAGNI / smallest complete diff; levels: `lite`, `full`, `ultra`). |
| `ponytail-review` | [`.agents/skills/ponytail-review/SKILL.md`](.agents/skills/ponytail-review/SKILL.md) | Reviewing a diff, commit, branch, or PR for bugs, security, scale, missing tests, and unnecessary code. |
| `ponytail-audit` | [`.agents/skills/ponytail-audit/SKILL.md`](.agents/skills/ponytail-audit/SKILL.md) | Whole-repo or module-level quality/security/scale/bloat audit report (read-only). |
| `ponytail-debt` | [`.agents/skills/ponytail-debt/SKILL.md`](.agents/skills/ponytail-debt/SKILL.md) | Listing all `shortcut:` / `ponytail:` deferral comments as a debt ledger. |
| `ponytail-gain` | [`.agents/skills/ponytail-gain/SKILL.md`](.agents/skills/ponytail-gain/SKILL.md) | Displaying the Ponytail benchmark impact summary. |
| `ponytail-help` | [`.agents/skills/ponytail-help/SKILL.md`](.agents/skills/ponytail-help/SKILL.md) | Quick reference for Ponytail levels, skills, and usage. |

When a task matches one of the skills above, read its `SKILL.md` in `.agents/skills/<name>/SKILL.md` first and follow its instructions.

## Environments & Safety

- **Production (`main`):** Runs `codemasti-api` on EC2 port `5001` with `~/codemasti/.env`, deployed automatically via `.github/workflows/prod-server-deploy.yml` (OIDC → ECR `codemasti/codemasti-api` → AWS SSM).
- **Dev (`dev`):** Spun up on demand via `.github/workflows/dev-server-up.yml` and torn down via `.github/workflows/dev-server-down.yml` on EC2 port `5002` with `~/codemasti/.env.dev` (testing Atlas DB, `DISABLE_SCHEDULERS=true`, `EMAIL_DISABLED=true`).
- **Secrets:** Never commit `.env`, `.env.dev`, API keys, database URIs, or hardcoded AWS account/instance IDs to git.
