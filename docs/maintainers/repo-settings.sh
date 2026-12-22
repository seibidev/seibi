#!/usr/bin/env bash
# Applies the GitHub repository settings described in docs/maintainers/README.md.
#
# Default is a dry run: it prints every gh command and JSON body and makes no
# network call. Nothing changes until you pass --apply.
#
#   docs/maintainers/repo-settings.sh              dry run
#   docs/maintainers/repo-settings.sh --apply      apply to seibidev/seibi
#   docs/maintainers/repo-settings.sh --repo o/r   target another repository
#
# Needs: gh (authenticated as an org owner or repo admin). Safe to re-run:
# every call sets a value, and rulesets are updated by name.
#
# Endpoint and field names were checked on 2026-12-21 against the GitHub REST
# OpenAPI description (github/rest-api-description, api.github.com.json) and the
# GraphQL schema (https://docs.github.com/public/fpt/schema.docs.graphql).
# Each call below carries its REST docs URL. Anything not confirmed is marked
# UNVERIFIED.
#
# Labels are synced from .github/labels.yml, and labels not in the file are
# deleted on --apply (each is printed first).
set -euo pipefail

REPO="seibidev/seibi"
APPLY=0

# Optional hardening, off by default. See README.md for the tradeoffs.
REQUIRE_SIGNED_COMMITS="${REQUIRE_SIGNED_COMMITS:-false}"
REQUIRE_CODE_OWNER_REVIEW="${REQUIRE_CODE_OWNER_REVIEW:-false}"

# Third-party actions the workflows use. GitHub-owned actions (actions/*,
# github/*) are covered by github_owned_allowed. Keep in sync with
# org-settings.sh and with the uses: lines in .github/workflows.
ALLOWED_PATTERNS=(
  "golangci/golangci-lint-action@*"
  "ossf/scorecard-action@*"
  "step-security/harden-runner@*"
  "zizmorcore/zizmor-action@*"
)

# Job names from .github/workflows. A required check matches the job name.
REQUIRED_CHECKS=(
  "Go: test"
  "Go: lint"
  "Go: govulncheck"
  "Security: CodeQL (Go)"
  "Security: dependency review"
  "Security: gitleaks"
  "Security: go-licenses"
  "CI: actionlint"
  "CI: zizmor"
  "CI: DCO sign-off"
)

API_VERSION="2022-11-28"
FAILED=()
PERMS_OK=0
PRIOR_PERMS=""

usage() {
  sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --apply) APPLY=1 ;;
    --dry-run) APPLY=0 ;;
    --repo)
      if [[ $# -lt 2 || -z "$2" || "$2" == -* ]]; then
        echo "--repo needs owner/name" >&2
        usage >&2
        exit 2
      fi
      REPO="$2"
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

if [[ ! "${REPO}" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
  echo "invalid repository: ${REPO}" >&2
  exit 2
fi
for flag in "${REQUIRE_SIGNED_COMMITS}" "${REQUIRE_CODE_OWNER_REVIEW}"; do
  if [[ "${flag}" != "true" && "${flag}" != "false" ]]; then
    echo "REQUIRE_* variables must be true or false" >&2
    exit 2
  fi
done
for check in "${REQUIRED_CHECKS[@]}" "${ALLOWED_PATTERNS[@]}"; do
  if [[ "${check}" == *'"'* || "${check}" == *'\'* ]]; then
    echo "check and pattern names must not contain quotes or backslashes: ${check}" >&2
    exit 2
  fi
done

OWNER="${REPO%%/*}"
NAME="${REPO##*/}"

if [[ "${APPLY}" -eq 1 ]]; then
  command -v gh >/dev/null || { echo "gh is required with --apply" >&2; exit 1; }
  gh auth status >/dev/null 2>&1 || { echo "gh is not authenticated" >&2; exit 1; }
  echo "APPLY: changing settings on ${REPO}"
else
  echo "DRY RUN: nothing is sent. Pass --apply to change ${REPO}."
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

checks_json() {
  local out="" check
  for check in "${REQUIRED_CHECKS[@]}"; do
    out="${out:+${out},}{\"context\":\"${check}\"}"
  done
  printf '[%s]' "${out}"
}

patterns_json() {
  local out="" pattern
  for pattern in "${ALLOWED_PATTERNS[@]}"; do
    out="${out:+${out},}\"${pattern}\""
  done
  printf '[%s]' "${out}"
}

# upsert_ruleset RULESET_NAME BODY: updates the ruleset with that name, or creates it.
# Docs: https://docs.github.com/rest/repos/rules#create-a-repository-ruleset
#       https://docs.github.com/rest/repos/rules#update-a-repository-ruleset
upsert_ruleset() {
  local rs_name="$1" body="$2" id
  if [[ "${APPLY}" -eq 0 ]]; then
    echo "  (apply looks up a ruleset named '${rs_name}' first: PUT /repos/${REPO}/rulesets/<id> if it exists, POST otherwise)"
    api POST "repos/${REPO}/rulesets" "${body}"
    return 0
  fi
  id="$(gh api -H "X-GitHub-Api-Version: ${API_VERSION}" "repos/${REPO}/rulesets?includes_parents=false" --paginate --jq ".[] | select(.name == \"${rs_name}\") | .id")" || return 1
  if [[ -n "${id}" ]]; then
    api PUT "repos/${REPO}/rulesets/${id}" "${body}"
  else
    api POST "repos/${REPO}/rulesets" "${body}"
  fi
}

# --- Repository options ------------------------------------------------------
# Docs: https://docs.github.com/rest/repos/repos#update-a-repository
# squash_merge_commit_message COMMIT_MESSAGES keeps each commit's Signed-off-by
# line in the squash commit body; PR_TITLE alone would drop the DCO trail.
# Web sign-off is set by org-settings.sh; once the org enforces it, the API
# rejects the repo field with HTTP 422.
repo_options() {
  api PATCH "repos/${REPO}" '{"allow_squash_merge":true,"allow_merge_commit":false,"allow_rebase_merge":false,"allow_auto_merge":false,"allow_update_branch":true,"delete_branch_on_merge":true,"squash_merge_commit_title":"PR_TITLE","squash_merge_commit_message":"COMMIT_MESSAGES","has_wiki":false,"has_projects":false,"has_issues":true}'
}

# The REST update call has no Discussions field, so use GraphQL updateRepository.
# Docs: https://docs.github.com/en/graphql/reference/mutations#updaterepository
discussions() {
  local mutation='mutation($id: ID!) { updateRepository(input: {repositoryId: $id, hasDiscussionsEnabled: true}) { repository { hasDiscussionsEnabled } } }'
  local lookup='query($owner: String!, $name: String!) { repository(owner: $owner, name: $name) { id } }'
  if [[ "${APPLY}" -eq 0 ]]; then
    echo "  gh api graphql -f query='${lookup}' -f owner=${OWNER} -f name=${NAME} --jq .data.repository.id"
    echo "  gh api graphql -f query='${mutation}' -f id=<repository-id>"
    return 0
  fi
  local id
  id="$(gh api graphql -f query="${lookup}" -f owner="${OWNER}" -f name="${NAME}" --jq .data.repository.id)" || return 1
  gh api graphql -f query="${mutation}" -f id="${id}" >/dev/null
}

# --- Actions -----------------------------------------------------------------
# Docs: https://docs.github.com/rest/actions/permissions#set-github-actions-permissions-for-a-repository
# sha_pinning_required makes GitHub reject any action not pinned to a full SHA.
# allowed_actions selected matches the organization policy (org-settings.sh), and
# keeps the repository restricted if it is ever moved or the org policy loosened.
actions_permissions() {
  if [[ "${APPLY}" -eq 1 ]]; then
    if PRIOR_PERMS="$(gh api -H "X-GitHub-Api-Version: ${API_VERSION}" "repos/${REPO}/actions/permissions" --jq '"-F enabled=\(.enabled) -f allowed_actions=\(.allowed_actions) -F sha_pinning_required=\(.sha_pinning_required)"')"; then
      echo "  current repo Actions policy (recovery below restores it): ${PRIOR_PERMS}"
    else
      PRIOR_PERMS=""
      echo "  could not read the current policy; record it from Settings > Actions > General before going on" >&2
    fi
  fi
  api PUT "repos/${REPO}/actions/permissions" '{"enabled":true,"allowed_actions":"selected","sha_pinning_required":true}' || return 1
  PERMS_OK=1
}

# Docs: https://docs.github.com/rest/actions/permissions#set-allowed-actions-and-reusable-workflows-for-a-repository
# Needs allowed_actions=selected first. patterns_allowed applies to public repositories.
# While the org selects actions, the repo inherits the org allowlist and GitHub
# refuses the PUT (409 Conflict); that is accepted and the read-back checks the list in
# force. No admin:org scope is needed. If the list in force fails the check, the
# repository blocks its own CI until it is fixed or reset. Never treat a failure here as ignorable.
allowed_actions() {
  local current pattern missing=0
  if [[ "${APPLY}" -eq 0 ]]; then
    api PUT "repos/${REPO}/actions/permissions/selected-actions" "{\"github_owned_allowed\":true,\"verified_allowed\":false,\"patterns_allowed\":$(patterns_json)}"
    echo "  the PUT may be refused with 409 when the organization owns the allowlist; apply then reads the list in force and the read-back decides"
    echo "  gh api repos/${REPO}/actions/permissions/selected-actions   (apply checks github_owned_allowed true, verified_allowed false and all ${#ALLOWED_PATTERNS[@]} patterns)"
    return 0
  fi
  if [[ "${PERMS_OK}" -ne 1 ]]; then
    echo "  SKIPPED: the repository Actions permissions step failed, so the allowlist was not sent." >&2
    echo "  ${REPO} was not switched to selected actions by this run; check Settings > Actions > General." >&2
    return 1
  fi
  # While the org selects actions, the repo PUT answers 409 "already set at the
  # organization" and only that answer means inherited; the read-back below decides.
  local body put_out
  body="{\"github_owned_allowed\":true,\"verified_allowed\":false,\"patterns_allowed\":$(patterns_json)}"
  if ! put_out="$(printf '%s' "${body}" | gh api --method PUT -H "X-GitHub-Api-Version: ${API_VERSION}" "repos/${REPO}/actions/permissions/selected-actions" --input - 2>&1 >/dev/null)"; then
    if [[ "${put_out}" == *"already set at the organization"* && ( "${put_out}" == *"(Conflict)"* || "${put_out}" == *"HTTP 409"* ) ]]; then
      echo "  the organization sets the allowlist; checking the one in force"
    else
      echo "  ${put_out}" >&2
      actions_lockout_warning "the allowlist PUT failed"
      return 1
    fi
  fi
  if ! current="$(gh api -H "X-GitHub-Api-Version: ${API_VERSION}" "repos/${REPO}/actions/permissions/selected-actions" --jq '"github_owned_allowed=\(.github_owned_allowed)", "verified_allowed=\(.verified_allowed)", (.patterns_allowed[]?)')"; then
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
    echo "  ERROR: ${1}. ${REPO} is now set to selected actions with no verified allowlist (its own or the organization's),"
    echo "  so its own CI is likely blocked. Fix the cause and re-run, or restore the prior policy with:"
    if [[ -n "${PRIOR_PERMS}" ]]; then
      echo "    gh api --method PUT repos/${REPO}/actions/permissions ${PRIOR_PERMS}"
    else
      echo "    gh api --method PUT repos/${REPO}/actions/permissions -F enabled=true -f allowed_actions=all   # prior value unknown; this allows all actions"
    fi
  } >&2
}

# Docs: https://docs.github.com/rest/actions/permissions#set-default-workflow-permissions-for-a-repository
workflow_token() {
  api PUT "repos/${REPO}/actions/permissions/workflow" '{"default_workflow_permissions":"read","can_approve_pull_request_reviews":false}'
}

# Docs: https://docs.github.com/rest/actions/permissions#set-fork-pr-contributor-approval-permissions-for-a-repository
fork_approval() {
  api PUT "repos/${REPO}/actions/permissions/fork-pr-contributor-approval" '{"approval_policy":"all_external_contributors"}'
}

# --- Security features -------------------------------------------------------
# Docs: https://docs.github.com/rest/repos/repos#update-a-repository (security_and_analysis)
# One call per feature, so a feature that is unavailable does not block the others.
secret_scanning() {
  api PATCH "repos/${REPO}" '{"security_and_analysis":{"secret_scanning":{"status":"enabled"}}}'
}
push_protection() {
  api PATCH "repos/${REPO}" '{"security_and_analysis":{"secret_scanning_push_protection":{"status":"enabled"}}}'
}
non_provider_patterns() {
  # UNVERIFIED: plan availability on a Free org public repo. The field exists in the API.
  api PATCH "repos/${REPO}" '{"security_and_analysis":{"secret_scanning_non_provider_patterns":{"status":"enabled"}}}'
}

# Docs: https://docs.github.com/rest/repos/repos#enable-private-vulnerability-reporting-for-a-repository
# Public repositories only: the call answers 422 while the repo is private.
private_vuln_reporting() {
  api PUT "repos/${REPO}/private-vulnerability-reporting"
}

# Docs: https://docs.github.com/rest/repos/repos#enable-vulnerability-alerts
dependabot_alerts() {
  api PUT "repos/${REPO}/vulnerability-alerts"
}

# Docs: https://docs.github.com/rest/repos/repos#enable-dependabot-security-updates
dependabot_security_updates() {
  api PUT "repos/${REPO}/automated-security-fixes"
}

# Docs: https://docs.github.com/rest/repos/repos#enable-immutable-releases
#       https://docs.github.com/rest/repos/repos#check-if-immutable-releases-are-enabled-for-a-repository
# Affects releases published after it is on. Works on a Free org (seen 2026-12-21).
immutable_releases() {
  # The check answers 200 with {"enabled":false} when off, so read the field.
  if [[ "${APPLY}" -eq 1 ]] && [[ "$(gh api -H "X-GitHub-Api-Version: ${API_VERSION}" "repos/${REPO}/immutable-releases" --jq .enabled 2>/dev/null)" == "true" ]]; then
    echo "  already enabled"
    return 0
  fi
  api PUT "repos/${REPO}/immutable-releases"
}

# --- Rulesets ----------------------------------------------------------------
# Docs: https://docs.github.com/rest/repos/rules#create-a-repository-ruleset
# Bypass: OrganizationAdmin (the org owner) is the only actor. On main the mode
# is pull_request, so the owner can merge a pull request past a failing rule but
# cannot push straight to main.
main_ruleset() {
  local rules='{"type":"deletion"},{"type":"non_fast_forward"},{"type":"required_linear_history"}'
  rules="${rules},{\"type\":\"pull_request\",\"parameters\":{\"required_approving_review_count\":0,\"dismiss_stale_reviews_on_push\":true,\"require_code_owner_review\":${REQUIRE_CODE_OWNER_REVIEW},\"require_last_push_approval\":false,\"required_review_thread_resolution\":true,\"allowed_merge_methods\":[\"squash\"]}}"
  rules="${rules},{\"type\":\"required_status_checks\",\"parameters\":{\"strict_required_status_checks_policy\":true,\"required_status_checks\":$(checks_json)}}"
  if [[ "${REQUIRE_SIGNED_COMMITS}" == "true" ]]; then
    rules="${rules},{\"type\":\"required_signatures\"}"
  fi
  upsert_ruleset "main protection" "{\"name\":\"main protection\",\"target\":\"branch\",\"enforcement\":\"active\",\"bypass_actors\":[{\"actor_id\":1,\"actor_type\":\"OrganizationAdmin\",\"bypass_mode\":\"pull_request\"}],\"conditions\":{\"ref_name\":{\"include\":[\"refs/heads/main\"],\"exclude\":[]}},\"rules\":[${rules}]}"
}

# Tags: no one but an org owner can move or delete a v* tag, and only the owner can create one.
# bypass_mode pull_request does not apply to tags, so the owner bypass is always.
tag_ruleset() {
  upsert_ruleset "release tags" '{"name":"release tags","target":"tag","enforcement":"active","bypass_actors":[{"actor_id":1,"actor_type":"OrganizationAdmin","bypass_mode":"always"}],"conditions":{"ref_name":{"include":["refs/tags/v*"],"exclude":[]}},"rules":[{"type":"creation"},{"type":"update","parameters":{"update_allows_fetch_and_merge":false}},{"type":"deletion"},{"type":"non_fast_forward"}]}'
}

# --- Labels: synced from .github/labels.yml ----------------------------------
# Docs: https://docs.github.com/rest/issues/labels
# The file is the source of truth. Apply creates missing labels, updates color
# or description when they differ, and deletes every label not in the file
# (GitHub's defaults too). Deleting a label removes it from all issues and
# pull requests, so every deletion is printed before it happens.
LABELS_FILE="${LABELS_FILE:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/.github/labels.yml}"
SEP=$'\037'

# read_labels_file: prints name<SEP>color<SEP>description per label. Accepts only
# the one-line shape documented in labels.yml and fails on anything else.
read_labels_file() {
  local re='^[[:space:]]*-[[:space:]]*\{[[:space:]]*name:[[:space:]]*"([^"]+)",[[:space:]]*color:[[:space:]]*"([0-9A-Fa-f]{6})",[[:space:]]*description:[[:space:]]*"([^"]*)"[[:space:]]*\}[[:space:]]*$'
  local line n=0 seen=""
  [[ -r "${LABELS_FILE}" ]] || { echo "  cannot read ${LABELS_FILE}" >&2; return 1; }
  while IFS= read -r line || [[ -n "${line}" ]]; do
    [[ "${line}" =~ ^[[:space:]]*(#.*)?$ || "${line}" == "labels:" ]] && continue
    if [[ ! "${line}" =~ ${re} ]]; then
      echo "  ${LABELS_FILE}: line not in the expected shape: ${line}" >&2
      return 1
    fi
    if [[ "${#BASH_REMATCH[3]}" -gt 100 ]]; then
      echo "  description over 100 characters: ${BASH_REMATCH[1]}" >&2
      return 1
    fi
    if grep -Fixq -- "${BASH_REMATCH[1]}" <<<"${seen}"; then
      echo "  duplicate label: ${BASH_REMATCH[1]}" >&2
      return 1
    fi
    seen="${seen}${BASH_REMATCH[1]}"$'\n'
    printf '%s%s%s%s%s\n' "${BASH_REMATCH[1]}" "${SEP}" "${BASH_REMATCH[2]}" "${SEP}" "${BASH_REMATCH[3]}"
    n=$((n + 1))
  done <"${LABELS_FILE}"
  [[ "${n}" -gt 0 ]] || { echo "  no labels found in ${LABELS_FILE}; refusing to delete everything" >&2; return 1; }
}

labels() {
  local wanted name color desc ename ecolor edesc existing="" line match="" to_delete="" lc_color
  wanted="$(read_labels_file)" || return 1
  if [[ "${APPLY}" -eq 0 ]]; then
    while IFS="${SEP}" read -r name color desc; do
      echo "  ensure label '${name}' (${color}, '${desc}'): create if missing, update if color or description differ"
    done <<<"${wanted}"
    echo "  delete every label in ${REPO} that is not one of the $(grep -c . <<<"${wanted}") above (apply lists each before deleting)"
    return 0
  fi
  existing="$(gh label list --repo "${REPO}" --limit 500 --json name,color,description --jq ".[] | [.name, .color, .description] | join(\"${SEP}\")")" || return 1

  # Deletions first, listed before any change is made.
  while IFS="${SEP}" read -r ename ecolor edesc; do
    [[ -n "${ename}" ]] || continue
    if ! cut -d"${SEP}" -f1 <<<"${wanted}" | grep -Fixq -- "${ename}"; then
      to_delete="${to_delete}${ename}"$'\n'
    fi
  done <<<"${existing}"
  if [[ -n "${to_delete}" ]]; then
    echo "  labels not in ${LABELS_FILE}, to be deleted (removed from every issue and pull request):"
    while IFS= read -r name; do
      [[ -n "${name}" ]] && echo "    - ${name}"
    done <<<"${to_delete}"
    while IFS= read -r name; do
      [[ -n "${name}" ]] || continue
      echo "  deleting label '${name}'"
      gh label delete "${name}" --repo "${REPO}" --yes >/dev/null || return 1
    done <<<"${to_delete}"
  else
    echo "  no labels to delete"
  fi

  while IFS="${SEP}" read -r name color desc; do
    match=""
    while IFS="${SEP}" read -r ename ecolor edesc; do
      if [[ "$(tr '[:upper:]' '[:lower:]' <<<"${ename}")" == "$(tr '[:upper:]' '[:lower:]' <<<"${name}")" ]]; then
        match=1
        break
      fi
    done <<<"${existing}"
    lc_color="$(tr '[:upper:]' '[:lower:]' <<<"${color}")"
    if [[ -z "${match}" ]]; then
      echo "  creating label '${name}'"
      gh label create "${name}" --repo "${REPO}" --color "${color}" --description "${desc}" >/dev/null || return 1
    elif [[ "${ename}" != "${name}" || "$(tr '[:upper:]' '[:lower:]' <<<"${ecolor}")" != "${lc_color}" || "${edesc}" != "${desc}" ]]; then
      echo "  updating label '${name}'"
      gh label edit "${ename}" --repo "${REPO}" --name "${name}" --color "${color}" --description "${desc}" >/dev/null || return 1
    else
      echo "  label '${name}' is up to date"
    fi
  done <<<"${wanted}"
}

step "Repository options: squash only, delete branch on merge, wiki and projects off" repo_options
step "Discussions on (GraphQL)" discussions
step "Actions: selected actions only, SHA pinning required" actions_permissions
step "Actions: allowed third-party actions" allowed_actions
step "Actions: read-only workflow token, cannot approve pull requests" workflow_token
step "Actions: approval for all outside contributors" fork_approval
step "Secret scanning" secret_scanning
step "Secret scanning push protection" push_protection
step "Secret scanning non-provider patterns" non_provider_patterns
step "Private vulnerability reporting" private_vuln_reporting
step "Dependabot alerts" dependabot_alerts
step "Dependabot security updates" dependabot_security_updates
step "Immutable releases" immutable_releases
step "Ruleset: main" main_ruleset
step "Ruleset: v* tags" tag_ruleset
step "Labels: sync from .github/labels.yml" labels

echo
cat <<'MANUAL'
== Manual steps the API cannot do (see docs/maintainers/README.md)
  - Organization hardening (2FA requirement, member privileges, Actions policy) is org-settings.sh; run it first.
  - Code security: leave CodeQL default setup off; the repo uses its own workflow.
  - Create the 'release' environment with a required reviewer before the first release.
  - Confirm each setting in Settings after the first apply; the API reports success per call, not per plan limit.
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
