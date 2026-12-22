# Maintainer notes: organization and repository settings

This page lists the GitHub settings that the `seibidev` organization and the `seibidev/seibi` repository depend on, and how to apply them. Two scripts apply the settings the API can set; a few API-capable settings are intentionally not scripted (see the section below), and some settings have no API at all:

- `org-settings.sh` hardens the organization: who can create and fork repositories, the Actions policy, the sign-off rule.
- `repo-settings.sh` configures the repository: merge methods, rulesets, security features, Actions.

Both are dry runs by default and both need an organization owner.

## Order

1. Sign in with `gh auth login`, then add the scope the organization Actions calls need: `gh auth refresh -h github.com -s admin:org`. Drop it again after step 2 (`gh auth refresh -h github.com -r admin:org`); step 4 does not need it.
2. `docs/maintainers/org-settings.sh`, read the output, then `docs/maintainers/org-settings.sh --apply`.
3. Do the manual organization steps the script prints (listed below).
4. `docs/maintainers/repo-settings.sh`, read the output, then `docs/maintainers/repo-settings.sh --apply`.

The organization goes first because its Actions policy sets the ceiling the repository policy sits under.

```sh
docs/maintainers/org-settings.sh             # dry run, the default: prints each call, sends nothing
docs/maintainers/org-settings.sh --apply     # applies to seibidev
docs/maintainers/org-settings.sh --org name  # another organization
docs/maintainers/repo-settings.sh            # dry run
docs/maintainers/repo-settings.sh --apply    # applies to seibidev/seibi
docs/maintainers/repo-settings.sh --repo owner/name
```

The dry runs make no network call. `repo-settings.sh --apply` also deletes every label that is not in `.github/labels.yml` (GitHub's defaults such as `duplicate`, `invalid`, `wontfix` included), which removes it from every issue and pull request; it prints each deletion before it happens. `--apply` needs the `gh` CLI, signed in as an owner. Both scripts are safe to run again: each call sets a value, and rulesets are updated by name. A failed step is reported at the end and does not stop the others.

## Organization settings (`org-settings.sh`)

| Setting | Value | Why |
|---|---|---|
| Repository creation | owner only (public, private and general flags all off) | No stray repositories under the organization's name. |
| Base permission | none | Members see only what a team or repository grants. |
| Forking private repositories | off | Private code stays where it is. |
| Web commit sign-off | required | Commits made in the web editor get a `Signed-off-by` line. |
| GitHub Pages by members | off | No unreviewed sites on the organization's domain. |
| Actions policy | selected actions only, full commit SHA pinning required | Only the allowed actions run, and only at an immutable version. |
| Allowed actions | Under `selected`, GitHub-owned actions and actions owned by the organization itself are also allowed, plus `golangci/golangci-lint-action@*`, `ossf/scorecard-action@*`, `step-security/harden-runner@*`, `zizmorcore/zizmor-action@*`; Marketplace verified creators not allowed | Exactly the third-party actions the workflows use. Add a pattern here and in `repo-settings.sh` in the same change that adds an action. |
| Workflow token | read-only, cannot approve pull requests | Workflows ask for more per job. |
| Fork pull request workflows (public repositories) | approval required for all outside contributors | A maintainer reads the diff, especially anything under `.github/workflows/`, before CI runs. |
| Fork pull request workflows (private repositories) | do not run, no secrets or write tokens sent | The private repository takes no outside contributions. |

### Manual organization steps

The REST API has no endpoint for these. The script prints them at the end.

1. Require two-factor authentication: Organization Settings, Authentication security, "Require two-factor authentication for everyone in the seibidev organization". Turn it on while every member already has 2FA, or they are removed.
2. Member privileges, "Repository visibility change": untick "Allow members to change repository visibilities".
3. Member privileges, "Repository deletion and transfer": untick "Allow members to delete or transfer repositories".
4. Member privileges, "Repository issue deletion": untick "Allow members to delete issues".
5. Member privileges, "Repository outside collaborators": leave "Allow repository administrators to invite outside collaborators" unticked.
6. Organization Settings, Actions, General: confirm the policy reads "Allow seibidev, and select non-seibidev, actions and reusable workflows" with the four patterns above.
7. Organization Settings, People: keep the owner list to the people who need it.

The menu wording above is from memory of the GitHub UI and was not re-checked against the live pages. The settings themselves do exist.

## Repository settings (`repo-settings.sh`)

## What it sets

| Setting | Value | Why |
|---|---|---|
| Merge methods | squash only | One commit per pull request, linear history. |
| Squash commit | title from the PR title, body from the commit messages | The body keeps each `Signed-off-by` line, so the DCO trail survives the squash. |
| Delete branch on merge | on | No stale branches. |
| Wiki, Projects | off | Docs live in the repo. |
| Discussions | on | Questions go there, not into issues. Set through GraphQL, because the REST update call has no field for it. |
| Actions token | read-only, cannot approve pull requests | Workflows ask for more per job. |
| Actions policy | selected actions only, full commit SHA required; the allowlist is the organization's | GitHub rejects any action that is not allowed or not pinned. While the organization selects actions, the repository inherits its allowlist and GitHub refuses a repository copy (HTTP 409), so the script accepts that 409 (any other failure marks the step FAILED and the run exits non-zero) and reads the list in force back and checks it, with no `admin:org` scope. Web commit sign-off is inherited the same way from the organization. |
| Fork pull request workflows | approval required for all outside contributors | A maintainer reads the diff, especially anything under `.github/workflows/`, before CI runs. |
| Secret scanning, push protection | on | Catches leaked credentials before and after a push. Non-provider patterns are requested too, but stay off on a Free organization (seen 2026-12-21: the call succeeds and the status reads disabled). |
| Private vulnerability reporting | on | Matches `SECURITY.md`. |
| Dependabot alerts and security updates | on | Version updates come from `.github/dependabot.yml`. |
| Immutable releases | on | A published release's tag and assets cannot be changed or deleted; the release title and notes can still be edited. Applies to releases published after it is on. |
| Ruleset `main protection` | see below | |
| Ruleset `release tags` | see below | |
| Labels | the set in `.github/labels.yml`; labels not in the file are deleted | One source of truth. See "Labels and triage" below. |
| Dependabot docker updates | not yet | Dependabot needs a Dockerfile in the repository. Add the `docker` ecosystem entry (weekly, grouped, 7-day cooldown, labels `dependencies` and `docker`) and the `docker` label in `.github/labels.yml` with the first Dockerfile. |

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

## Labels and triage

`.github/labels.yml` is the label set. `repo-settings.sh --apply` creates missing labels, updates a label whose color or description differs, and deletes labels that are not in the file. One label per line, in the shape the file's header describes; the script stops on a line it cannot read. To add a label, add a line and re-run the script. Every label named in `.github/dependabot.yml` must be in the file, or Dependabot cannot apply it.

| Group | Labels | Meaning |
|---|---|---|
| Type | `bug`, `enhancement`, `new-check`, `documentation`, `question` | What kind of issue it is. The issue forms set `bug`, `new-check` or `enhancement`. |
| Area | `area/engine`, `area/collector`, `area/catalog`, `area/cli`, `area/ci`, `area/docs` | Which part of the project it touches. Dependabot's GitHub Actions updates get `area/ci`. |
| Provider | `provider/aws` | Which cloud provider. Add one `provider/<name>` line per provider when it is supported. |
| Status | `needs-triage`, `needs-info`, `accepted`, `blocked` | Where it stands; see below. |
| Community | `good first issue`, `help wanted` | Set by hand on accepted issues that suit an outside contributor. |
| Special | `security`, `dependencies`, `ai-assisted`, `go` | `dependencies` and `go` are set by Dependabot on its pull requests. `ai-assisted` is set by hand when the author ticks the AI box in the pull request template. `security` marks hardening work or a fixed vulnerability; reports of an unfixed vulnerability never belong in a public issue. |

Status labels, in triage:

- `needs-triage`: every issue form adds it. It means the maintainer has not read the issue yet. Remove it once you have.
- `needs-info`: the issue lacks what is needed to act on it. Ask the question in a comment and add this label; it comes off when the reporter answers.
- `accepted`: confirmed, in scope, and open for work. Replace `needs-triage` with it.
- `blocked`: accepted but waiting on something else, for example an upstream change or another issue. Say what it waits on in a comment.

Nothing applies or removes these labels automatically. Auto-labeling workflows are not set up: labeling from an issue or pull request body needs a `pull_request_target` workflow, which the project avoids for now.

## What needs an organization owner

- Rulesets, Actions permissions and security settings need repository admin.
- Everything in `org-settings.sh` needs an owner, and the organization Actions calls need the `admin:org` token scope. `repo-settings.sh` does not need it: drop the scope after `org-settings.sh`.
- The bypass actor is `OrganizationAdmin`, so only owners can bypass.

## What the API cannot do (repository)

The API can do the first two, but they are not scripted here. Do all three in the GitHub UI:

1. Leave CodeQL default setup off. The repository runs CodeQL from its own workflow, and both at once make the upload fail. The API can set it (`PATCH /repos/{owner}/{repo}/code-scanning/default-setup` with `state: not-configured`); it is not scripted here.
2. Create the `release` environment with a required reviewer before the first release. The API can do it (`PUT /repos/{owner}/{repo}/environments/{name}`), but it needs the reviewer's numeric id, so it is not scripted here. Environment protection rules on a Free organization work only on public repositories.
3. After the first `--apply`, open Settings and check each item. The API reports success per call, not whether the plan includes the feature.

## The repository is public

The repository has been public since 2026-12-21, so all ten required checks stay in `REQUIRED_CHECKS`, including `Security: CodeQL (Go)` and `Security: dependency review`. Private vulnerability reporting, secret scanning and push protection are available to public repositories. The OpenSSF Scorecard job runs on pushes to `main` and on a schedule.

## Maintainer account security

The organization is only as safe as the accounts that own it.

- Two-factor authentication on every owner account, with a passkey or a hardware security key. Avoid SMS. Keep recovery codes offline.
- No broad long-lived tokens. Prefer the `gh auth login` browser flow. If a token is unavoidable, use a fine-grained token with one repository, the least permissions and a short expiry. Do not keep a classic token with `repo` or `admin:org` scope; run `gh auth refresh -s admin:org` for the org script, then `gh auth refresh -h github.com -r admin:org` to drop the scope.
- Sign commits with an SSH signing key: `git config gpg.format ssh`, `git config user.signingkey ~/.ssh/<key>.pub`, `git config commit.gpgsign true`, then add the same public key to GitHub as a signing key (Settings, SSH and GPG keys, New SSH key, type Signing Key). Signing is separate from the DCO sign-off.
- Review Settings, Applications and Settings, SSH and GPG keys now and then, and revoke what you do not recognize.
- Keep the organization owner list short, and use a separate account for day-to-day work if more people ever join.

## Checked against the docs

Endpoint and field names were checked on 2026-12-21 against the GitHub REST OpenAPI description (`github/rest-api-description`) and the GraphQL schema. The REST pages are under https://docs.github.com/rest/orgs/orgs, https://docs.github.com/rest/repos/repos, https://docs.github.com/rest/repos/rules and https://docs.github.com/rest/actions/permissions. The signed-commits behavior comes from https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches.

Not confirmed:

- The ruleset signed-commits rule is assumed to behave like the branch protection rule described on that page.
- Whether the four-field private-repository fork body is accepted while `run_workflows_from_fork_pull_requests` is false.
- How the organization Actions policy treats the organization's other (private) repository. The restrictions apply organization-wide, and `patterns_allowed` is documented as applying to public repositories, so a private repository's workflows that use actions outside the allowlist may stop running. After `--apply`, check one workflow run in each other repository.
- The exact UI menu wording in the manual steps.
