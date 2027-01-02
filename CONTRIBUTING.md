# Contributing to TimeFloo

Thank you for contributing to **TimeFloo** (`lovgeb/TimeFloo`). Before opening a pull request, please review [`AGENTS.md`](AGENTS.md) for privacy, architecture, and public-repo compliance rules, and [`COMPLIANCE.md`](COMPLIANCE.md) for clean-room boundaries.

## Pull Request Workflow

All changes to `main` must enter through a pull request from a feature or topic branch:

1. **Create a focused branch** from `main` tied to a single milestone item in [`PLAN.md`](PLAN.md).
2. **Run local verification checks** (see [Local Verification Commands](#local-verification-commands)).
3. **Open a pull request against `main`**:
   - GitHub automatically requests review from matching owners in [`.github/CODEOWNERS`](.github/CODEOWNERS).
   - At least **1 approving review** (including code owner approval) is required before merging.
   - Pushing new commits dismisses stale approvals.
   - All review conversations must be resolved before merging.
4. **Never push directly to `main`, force push, or delete `main`**:
   - These protections are enforced at the GitHub repository level via the version-controlled ruleset in [`.github/rulesets/main.json`](.github/rulesets/main.json).

## Branch Ruleset as Code

Branch protection for `main` is stored in git at [`.github/rulesets/main.json`](.github/rulesets/main.json) and applied via [`scripts/apply-branch-ruleset.sh`](scripts/apply-branch-ruleset.sh).

Current rules enforced on the default branch (`~DEFAULT_BRANCH` / `main`):

- **Block branch deletion** (`deletion`)
- **Block force pushes / non-fast-forward history rewrites** (`non_fast_forward`)
- **Require pull requests before merging** (`pull_request`), with:
  - `required_approving_review_count: 1`
  - `dismiss_stale_reviews_on_push: true`
  - `require_code_owner_review: true`
  - `required_review_thread_resolution: true`
- **No bypass actors** (`bypass_actors: []`)

### Applying or Updating the Ruleset (Maintainers)

Because read-only tokens cannot mutate repository settings, a repository administrator must run the idempotent apply script after ruleset changes are merged:

```bash
# Preview the validated payload and API operation without mutating GitHub settings
./scripts/apply-branch-ruleset.sh --dry-run

# Create or update the ruleset on GitHub (requires `gh auth login` with admin access)
./scripts/apply-branch-ruleset.sh

# Verify active rules on main
gh api repos/lovgeb/TimeFloo/rules/branches/main
```

### Adding `required_status_checks` in Phase 1

`required_status_checks` is intentionally omitted from `.github/rulesets/main.json` until Phase 1 CI workflows exist, because requiring check names that do not yet report on pull requests would block all merges to `main`.

Once Phase 1 CI workflows are active and reporting check runs on pull requests:

1. Find the exact check-run names reported on a recent PR commit:

   ```bash
   gh api repos/lovgeb/TimeFloo/commits/<commit-sha>/check-runs --jq '.check_runs[].name'
   ```

2. Add a `required_status_checks` entry to the `rules` array in `.github/rulesets/main.json` in a pull request:

   ```json
   {
     "type": "required_status_checks",
     "parameters": {
       "strict_required_status_checks_policy": true,
       "do_not_enforce_on_create": false,
       "required_status_checks": [
         {
           "context": "<exact-check-run-name>"
         }
       ]
     }
   }
   ```

3. Validate locally with `python3 -m json.tool .github/rulesets/main.json` and `./scripts/apply-branch-ruleset.sh --dry-run`.
4. After the PR merges, a maintainer runs `./scripts/apply-branch-ruleset.sh` and verifies with `gh api repos/lovgeb/TimeFloo/rules/branches/main`.

## Local Verification Commands

Run these checks locally before opening or updating a pull request:

```bash
# Validate v1 JSON Schema contracts
for f in schema/v1/*.json; do python3 -m json.tool "$f" > /dev/null && echo "OK: $f"; done

# Validate GitHub Repository Ruleset JSON
python3 -m json.tool .github/rulesets/main.json > /dev/null && echo "OK: .github/rulesets/main.json"

# Check ruleset apply script syntax and run dry-run preview
bash -n scripts/apply-branch-ruleset.sh && ./scripts/apply-branch-ruleset.sh --dry-run
```
