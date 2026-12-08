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

## Environments & Safety

- **Production (`main`):** Runs `codemasti-api` on EC2 port `5001` with `~/codemasti/.env`, deployed automatically via `.github/workflows/prod-server-deploy.yml` (OIDC → ECR `codemasti/codemasti-api` → AWS SSM).
- **Dev (`dev`):** Spun up on demand via `.github/workflows/dev-server-up.yml` and torn down via `.github/workflows/dev-server-down.yml` on EC2 port `5002` with `~/codemasti/.env.dev` (testing Atlas DB, `DISABLE_SCHEDULERS=true`, `EMAIL_DISABLED=true`).
- **Secrets:** Never commit `.env`, `.env.dev`, API keys, database URIs, or hardcoded AWS account/instance IDs to git.
