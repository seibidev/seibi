#!/usr/bin/env bash
# Applies the GitHub organization hardening described in docs/maintainers/README.md.
#
# Default is a dry run: it prints every gh command and JSON body and makes no
# network call. Nothing changes until you pass --apply.
#
#   docs/maintainers/org-settings.sh               dry run
#   docs/maintainers/org-settings.sh --apply       apply to seibidev
#   docs/maintainers/org-settings.sh --org name    target another organization
#
# Needs: gh authenticated as an organization owner, with the admin:org scope for
# the Actions policy calls (gh auth refresh -h github.com -s admin:org).
# Safe to re-run: every call sets a value. Run this before repo-settings.sh.
#
# Endpoint and field names were checked on 2026-12-21 against the GitHub REST
# OpenAPI description (github/rest-api-description, api.github.com.json).
# Each call below carries its REST docs URL. Anything not confirmed is marked
# UNVERIFIED.
set -euo pipefail

ORG="seibidev"
APPLY=0

# Third-party actions the workflows use. GitHub-owned actions (actions/*,
# github/*) are covered by github_owned_allowed. Keep in sync with
# repo-settings.sh and with the uses: lines in .github/workflows.
ALLOWED_PATTERNS=(
  "golangci/golangci-lint-action@*"
  "ossf/scorecard-action@*"
  "step-security/harden-runner@*"
  "zizmorcore/zizmor-action@*"
)

API_VERSION="2022-11-28"
FAILED=()
POLICY_OK=0

usage() {
  sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --apply) APPLY=1 ;;
    --dry-run) APPLY=0 ;;
    --org)
      if [[ $# -lt 2 || -z "$2" || "$2" == -* ]]; then
        echo "--org needs a name" >&2
        usage >&2
        exit 2
      fi
      ORG="$2"
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

if [[ ! "${ORG}" =~ ^[A-Za-z0-9_.-]+$ ]]; then
  echo "invalid organization: ${ORG}" >&2
  exit 2
fi
for pattern in "${ALLOWED_PATTERNS[@]}"; do
  if [[ "${pattern}" == *'"'* || "${pattern}" == *'\'* ]]; then
    echo "pattern must not contain quotes or backslashes: ${pattern}" >&2
    exit 2
  fi
done

if [[ "${APPLY}" -eq 1 ]]; then
  command -v gh >/dev/null || { echo "gh is required with --apply" >&2; exit 1; }
  gh auth status >/dev/null 2>&1 || { echo "gh is not authenticated" >&2; exit 1; }
  echo "APPLY: changing settings on organization ${ORG}"
else
  echo "DRY RUN: nothing is sent. Pass --apply to change ${ORG}."
fi

# api METHOD PATH [JSON_BODY]
api() {
  local method="$1" path="$2" body="${3:-}"
  if [[ "${APPLY}" -eq 0 ]]; then
    if [[ -n "${body}" ]]; then
      echo "  gh api --method ${method} ${path} --input -"
      echo "  ${body}"
    else
      echo "  gh api --method ${method} ${path}"
    fi
    return 0
  fi
  if [[ -n "${body}" ]]; then
    printf '%s' "${body}" | gh api --method "${method}" -H "X-GitHub-Api-Version: ${API_VERSION}" "${path}" --input - >/dev/null
  else
    gh api --method "${method}" -H "X-GitHub-Api-Version: ${API_VERSION}" "${path}" >/dev/null
  fi
}

# step LABEL COMMAND [ARGS...]: runs one setting and records a failure
# instead of stopping, so one unavailable feature does not block the rest.
step() {
  local label="$1"
  shift
  echo
  echo "== ${label}"
  if ! "$@"; then
    echo "  FAILED: ${label}" >&2
    FAILED+=("${label}")
  fi
}

patterns_json() {
  local out="" pattern
  for pattern in "${ALLOWED_PATTERNS[@]}"; do
    out="${out:+${out},}\"${pattern}\""
  done
  printf '[%s]' "${out}"
}

# --- Members and repositories ------------------------------------------------
# Docs: https://docs.github.com/rest/orgs/orgs#update-an-organization
# Only owners can create repositories: the three create flags are all false.
# members_allowed_repository_creation_type is deprecated and overrides these
# flags, so it is not sent. internal repositories need an enterprise account.
# default_repository_permission none: members get no access unless a team or a
# repository grants it. members_can_create_pages false: no Pages sites by members.
member_privileges() {
  api PATCH "orgs/${ORG}" '{"members_can_create_repositories":false,"members_can_create_public_repositories":false,"members_can_create_private_repositories":false,"default_repository_permission":"none","members_can_fork_private_repositories":false,"web_commit_signoff_required":true,"members_can_create_pages":false}'
}

# --- Actions policy ----------------------------------------------------------
# Docs: https://docs.github.com/rest/actions/permissions#set-github-actions-permissions-for-an-organization
# enabled_repositories is required by the API. sha_pinning_required makes GitHub
# reject any action that is not pinned to a full commit SHA.
actions_policy() {
  if [[ "${APPLY}" -eq 1 ]]; then
    echo "  current org Actions policy (note it, recovery below restores it):"
    if ! gh api -H "X-GitHub-Api-Version: ${API_VERSION}" "orgs/${ORG}/actions/permissions" --jq '"    enabled_repositories=\(.enabled_repositories) allowed_actions=\(.allowed_actions) sha_pinning_required=\(.sha_pinning_required)"'; then
      echo "  could not read the current policy; record it from Settings > Actions > General before going on" >&2
    fi
  fi
  api PUT "orgs/${ORG}/actions/permissions" '{"enabled_repositories":"all","allowed_actions":"selected","sha_pinning_required":true}' || return 1
  POLICY_OK=1
}

# Docs: https://docs.github.com/rest/actions/permissions#set-allowed-actions-and-reusable-workflows-for-an-organization
# Needs allowed_actions=selected first. GitHub documents patterns_allowed as applying
# to public repositories; what it does to a private repository's workflows is
# UNVERIFIED, so a private repo that uses other actions may stop running them.
# verified_allowed false: a Marketplace "verified creator" badge is not a trust decision.
# The previous step left the whole organization on "selected", so if this call or
# the check after it fails, every repository may be blocked from running its CI.
# Never treat a failure here as ignorable.
allowed_actions() {
  local current pattern missing=0
  if [[ "${APPLY}" -eq 0 ]]; then
    api PUT "orgs/${ORG}/actions/permissions/selected-actions" "{\"github_owned_allowed\":true,\"verified_allowed\":false,\"patterns_allowed\":$(patterns_json)}"
    echo "  gh api orgs/${ORG}/actions/permissions/selected-actions   (apply checks github_owned_allowed true, verified_allowed false and all ${#ALLOWED_PATTERNS[@]} patterns)"
    return 0
  fi
  if [[ "${POLICY_OK}" -ne 1 ]]; then
    echo "  SKIPPED: the org Actions policy step failed, so the allowlist was not sent." >&2
    echo "  Check Settings > Actions > General for ${ORG} before re-running." >&2
    return 1
  fi
  if ! api PUT "orgs/${ORG}/actions/permissions/selected-actions" "{\"github_owned_allowed\":true,\"verified_allowed\":false,\"patterns_allowed\":$(patterns_json)}"; then
    actions_lockout_warning "the allowlist PUT failed"
    return 1
  fi
  if ! current="$(gh api -H "X-GitHub-Api-Version: ${API_VERSION}" "orgs/${ORG}/actions/permissions/selected-actions" --jq '"github_owned_allowed=\(.github_owned_allowed)", "verified_allowed=\(.verified_allowed)", (.patterns_allowed[]?)')"; then
    actions_lockout_warning "the allowlist could not be read back"
    return 1
  fi
  for pattern in "github_owned_allowed=true" "verified_allowed=false" "${ALLOWED_PATTERNS[@]}"; do
    if ! grep -Fxq -- "${pattern}" <<<"${current}"; then
      echo "  missing or wrong in the allowlist read back: ${pattern}" >&2
      missing=1
    fi
  done
  if [[ "${missing}" -ne 0 ]]; then
    actions_lockout_warning "the allowlist read back is incomplete or wrong"
    return 1
  fi
  echo "  verified: github_owned_allowed true, verified_allowed false, all ${#ALLOWED_PATTERNS[@]} patterns present"
}

actions_lockout_warning() {
  {
    echo "  ERROR: ${1}. Organization ${ORG} is now set to selected actions with no verified allowlist,"
    echo "  so EVERY repository in the organization may be blocked from running its CI."
    echo "  Fix the cause and re-run, or restore the old policy with:"
    echo "    gh api --method PUT orgs/${ORG}/actions/permissions -F enabled_repositories=all -f allowed_actions=all"
    echo "  Use the prior values printed above if they differed, and restore sha_pinning_required"
    echo "  as it was (add -F sha_pinning_required=false if it was off, as the printed prior value shows)."
  } >&2
}

# Docs: https://docs.github.com/rest/actions/permissions#set-default-workflow-permissions-for-an-organization
workflow_token() {
  api PUT "orgs/${ORG}/actions/permissions/workflow" '{"default_workflow_permissions":"read","can_approve_pull_request_reviews":false}'
}

# Docs: https://docs.github.com/rest/actions/permissions#set-fork-pr-contributor-approval-permissions-for-an-organization
fork_approval() {
  api PUT "orgs/${ORG}/actions/permissions/fork-pr-contributor-approval" '{"approval_policy":"all_external_contributors"}'
}

# Docs: https://docs.github.com/rest/actions/permissions#set-private-repo-fork-pr-workflow-settings-for-an-organization
# Private repositories: fork workflows do not run. The other three
# fields are sent so a later change of the first one cannot expose secrets or tokens.
# UNVERIFIED: whether the API accepts the three extra fields while the first is false.
private_fork_workflows() {
  api PUT "orgs/${ORG}/actions/permissions/fork-pr-workflows-private-repos" '{"run_workflows_from_fork_pull_requests":false,"send_write_tokens_to_workflows":false,"send_secrets_and_variables":false,"require_approval_for_fork_pr_workflows":true}'
}

step "Members: owner-only repository creation, no default access, no private forks, web sign-off, no Pages" member_privileges
step "Actions: selected actions only, full SHA pinning required" actions_policy
step "Actions: allowed third-party actions" allowed_actions
step "Actions: read-only workflow token, cannot approve pull requests" workflow_token
step "Actions: approval for all outside contributors (fork pull requests)" fork_approval
step "Actions: no fork pull request workflows on private repositories" private_fork_workflows

echo
cat <<MANUAL
== Manual steps the API cannot do (see docs/maintainers/README.md)
  The REST API has no endpoint for these. Do them in the GitHub UI as an owner.
  - Require two-factor authentication for members:
      github.com/organizations/${ORG}/settings/security  (Settings > Authentication security > Require two-factor authentication for everyone)
    Do it while the org has only owners who already use 2FA, so nobody is removed.
  - Members cannot change repository visibility:
      Settings > Member privileges > Repository visibility change > untick "Allow members to change repository visibilities for this organization"
  - Members cannot delete or transfer repositories:
      Settings > Member privileges > Repository deletion and transfer > untick "Allow members to delete or transfer repositories for this organization"
  - Members cannot delete issues:
      Settings > Member privileges > Repository issue deletion > untick "Allow members to delete issues for this organization"
  - Members cannot invite outside collaborators:
      Settings > Member privileges > Repository outside collaborators > leave "Allow repository administrators to invite outside collaborators" unticked
  - Check Settings > Actions > General afterwards: the policy must read "Allow ${ORG}, and select non-${ORG}, actions and reusable workflows".
  - These Actions restrictions apply to every repository in ${ORG}, not only the open-source one.
    After --apply, check one workflow run in each other repository: a private repository whose
    workflows use actions outside the allowlist may stop running them (UNVERIFIED for private repos).
  - Audit the owner list (Settings > People): keep owners to the people who need it.
MANUAL

if [[ "${#FAILED[@]}" -gt 0 ]]; then
  echo
  echo "These steps failed and need a look:" >&2
  printf '  - %s\n' "${FAILED[@]}" >&2
  exit 1
fi
if [[ "${APPLY}" -eq 0 ]]; then
  echo
  echo "Dry run complete. Re-run with --apply to make these changes."
fi
