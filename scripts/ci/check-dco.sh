#!/usr/bin/env bash
# Checks that every non-merge commit in BASE..HEAD carries a Signed-off-by
# line that matches the commit author. Usage: check-dco.sh BASE HEAD
# Env PR_AUTHOR: login of the pull request author. In a pull request opened by
# dependabot[bot], commits authored by Dependabot are exempt, because the bot
# cannot certify the DCO and the maintainer reviews and merges it. Any other
# commit pushed onto such a branch still needs a sign-off. The author email
# is not proof: someone with write access could set it, which review covers.
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "usage: $0 BASE HEAD" >&2
  exit 2
fi
base="$1"
head="$2"

dependabot_email="49699333+dependabot[bot]@users.noreply.github.com"

# Capture first: a process substitution would hide a rev-list failure.
if ! commits="$(git rev-list --no-merges "${base}..${head}")"; then
  echo "DCO: cannot resolve the range ${base}..${head}" >&2
  exit 1
fi
# A pull request always has at least one non-merge commit, so zero is an error.
if [[ -z "${commits}" ]]; then
  echo "DCO: no commits in ${base}..${head}, refusing to pass an empty range" >&2
  exit 1
fi

failed=0
count=0
while IFS= read -r sha; do
  count=$((count + 1))
  author="$(git log -1 --format='%an <%ae>' "${sha}")"
  if [[ "${PR_AUTHOR:-}" == "dependabot[bot]" ]] && [[ "$(git log -1 --format='%ae' "${sha}")" == "${dependabot_email}" ]]; then
    echo "DCO: ${sha} skipped, authored by Dependabot"
    continue
  fi
  want="$(printf 'Signed-off-by: %s' "${author}" | tr '[:upper:]' '[:lower:]')"
  found=0
  # Only the trailer block counts, not a line quoted in the body.
  trailers="$(git log -1 --format='%B' "${sha}" | git interpret-trailers --parse --no-divider)"
  while IFS= read -r line; do
    have="$(printf '%s' "${line}" | tr '[:upper:]' '[:lower:]')"
    if [[ "${have}" == "${want}" ]]; then
      found=1
      break
    fi
  done <<<"${trailers}"
  if [[ "${found}" -eq 0 ]]; then
    echo "DCO: ${sha} is missing 'Signed-off-by: ${author}'" >&2
    failed=1
  fi
done <<<"${commits}"

if [[ "${failed}" -ne 0 ]]; then
  echo "DCO: fix with 'git commit -s --amend' or 'git rebase --signoff'" >&2
  exit 1
fi
echo "DCO: ${count} commit(s) checked, all signed off"
