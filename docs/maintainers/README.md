# Maintainer notes: repository settings

This page lists the GitHub settings that `seibidev/seibi` depends on and how to apply them. The script `repo-settings.sh` sets everything the API allows. Run it as a repository admin or organization owner.

```sh
docs/maintainers/repo-settings.sh            # dry run, the default: prints each call, sends nothing
docs/maintainers/repo-settings.sh --apply    # applies to seibidev/seibi
docs/maintainers/repo-settings.sh --repo owner/name
```

The dry run makes no network call. `--apply` needs the `gh` CLI, signed in with admin rights on the repository. The script is safe to run again: each call sets a value, and rulesets are updated by name. A failed step is reported at the end and does not stop the others.

## What it sets

| Setting | Value | Why |
|---|---|---|
| Merge methods | squash only | One commit per pull request, linear history. |
| Squash commit | title from the PR title, body from the commit messages | The body keeps each `Signed-off-by` line, so the DCO trail survives the squash. |
| Delete branch on merge | on | No stale branches. |
| Wiki, Projects | off | Docs live in the repo. |
| Web commit sign-off | required | Commits made in the web editor get a `Signed-off-by` line. |
| Discussions | on | Questions go there, not into issues. Set through GraphQL, because the REST update call has no field for it. |
| Actions token | read-only, cannot approve pull requests | Workflows ask for more per job. |
| Actions pinning | full commit SHA required | GitHub rejects any action that is not pinned. |
| Fork pull request workflows | approval required for all outside contributors | A maintainer reads the diff, especially anything under `.github/workflows/`, before CI runs. |
| Secret scanning, push protection, non-provider patterns | on | Catches leaked credentials before and after a push. |
| Private vulnerability reporting | on | Matches `SECURITY.md`. |
| Dependabot alerts and security updates | on | Version updates come from `.github/dependabot.yml`. |
| Immutable releases | on | A published release and its tag cannot be changed. Applies to releases published after it is on. |
| Ruleset `main protection` | see below | |
| Ruleset `release tags` | see below | |
| Labels | `dependencies`, `go`, `ci` | `.github/dependabot.yml` uses them. Existing labels are left as they are. |
| Dependabot docker updates | not yet | Dependabot needs a Dockerfile in the repository. Add the `docker` ecosystem entry (weekly, grouped, 7-day cooldown, labels `dependencies` and `docker`) and the `docker` label with the first Dockerfile. |

### Ruleset `main protection`

Applies to `refs/heads/main`.

- Pull request required, squash merge only, zero approvals, conversations must be resolved, stale approvals dismissed on push.
- Linear history, no force pushes, no deletion.
- Branch must be up to date before merging.
- Required status checks, by job name. They match the `name:` of each job in `.github/workflows`:
  `Go: test`, `Go: lint`, `Go: govulncheck`, `Security: CodeQL (Go)`, `Security: dependency review`, `Security: gitleaks`, `Security: go-licenses`, `CI: actionlint`, `CI: zizmor`, `CI: DCO sign-off`.
  Change the list in the script and the workflow job names together. `Security: OpenSSF Scorecard` is not required: it runs only on pushes to `main` and on a schedule, and only once the repository is public.
- Approvals are zero because the project has one maintainer, and GitHub does not let an author approve their own pull request. Raise it to 1 when a second maintainer joins.

Bypass: the organization owner is the only bypass actor, in `pull_request` mode. The owner can merge a pull request past a failing rule, but cannot push to `main` directly. Every bypass appears in the audit log.

Two switches are off by default. Set them in the environment to turn them on:

- `REQUIRE_SIGNED_COMMITS=true` adds the signed-commits rule. GitHub documents that unsigned commits on the head branch can block a squash merge even though GitHub signs the squash commit itself. Contributors would then have to sign every commit, which is a high bar for a first pull request. This is separate from the DCO: the DCO sign-off is a `Signed-off-by` line, a signature is a cryptographic proof.
- `REQUIRE_CODE_OWNER_REVIEW=true` requires a review from the owners in `CODEOWNERS`. With a single maintainer this blocks every pull request the maintainer opens, so turn it on only with a second code owner.

### Ruleset `release tags`

Applies to `refs/tags/v*`. Creation, update, deletion and non-fast-forward updates are restricted. The organization owner can bypass, because someone has to create the tag for a release. The `GITHUB_TOKEN` of a workflow cannot create these tags. Immutable releases protect a tag once its release is published.

## What needs an organization owner

- Rulesets, Actions permissions and security settings need repository admin.
- Organization-wide policies need an owner: the two-factor requirement, the organization Actions policy (it can only be stricter than the repository setting) and organization-level immutable releases.
- The bypass actor is `OrganizationAdmin`, so only owners can bypass.

## What the API cannot do

Do these by hand in the GitHub UI:

1. Leave CodeQL default setup off. The repository runs CodeQL from its own workflow, and both at once make the upload fail.
2. Create the `release` environment with a required reviewer before the first release. Environment protection rules on a Free organization work only on public repositories.
3. Require two-factor authentication for the organization (Settings, Authentication security).
4. After the first `--apply`, open Settings and check each item. The API reports success per call, not whether the plan includes the feature.

## While the repository is private

Several settings need a public repository or GitHub code security features, and the script will report them as failed until then:

- Private vulnerability reporting is for public repositories.
- CodeQL results and dependency review need code security on a private repository. Until the repository is public, `Security: CodeQL (Go)` and `Security: dependency review` can fail on pull requests. Either make the repository public first, or leave those two out of `REQUIRED_CHECKS` until then.
- Secret scanning, push protection and non-provider patterns are free on public repositories.
- The OpenSSF Scorecard job skips itself while the repository is private, because `publish_results` is valid only on public repositories.

## Checked against the docs

Endpoint and field names were checked on 2026-12-21 against the GitHub REST OpenAPI description (`github/rest-api-description`) and the GraphQL schema. The REST pages are under https://docs.github.com/rest/repos/repos, https://docs.github.com/rest/repos/rules and https://docs.github.com/rest/actions/permissions. The signed-commits behavior comes from https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches.

Not confirmed:

- Whether immutable releases and non-provider patterns are available on a Free organization. The endpoints exist. Plan limits are not stated in the API description.
- The ruleset signed-commits rule is assumed to behave like the branch protection rule described on that page.
