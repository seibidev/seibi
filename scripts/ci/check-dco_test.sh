#!/usr/bin/env bash
# Tests check-dco.sh against throwaway repositories under $TMPDIR.
set -euo pipefail

script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/check-dco.sh"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
pass=0
fail=0

# GIT_* variables from a calling hook would point git at the wrong repository.
g() { env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE git -C "${work}/r" "$@"; }

new_repo() {
  rm -rf "${work}/r"
  mkdir "${work}/r"
  g init -q -b main
  g config commit.gpgsign false
  g config user.name "Ada Dev"
  g config user.email "ada@example.com"
  g commit -q --allow-empty -m "base"
}

run() { (cd "${work}/r" && env -u GIT_DIR -u GIT_WORK_TREE "$@" >/dev/null 2>&1); }

expect() {
  local name="$1" want="$2"
  shift 2
  local got=0
  run "$@" || got=$?
  if [[ "${got}" -eq "${want}" ]]; then
    pass=$((pass + 1))
    echo "ok   ${name}"
  else
    fail=$((fail + 1))
    echo "FAIL ${name}: exit ${got}, want ${want}"
  fi
}

new_repo
g commit -q --allow-empty -s -m "signed"
expect "signed commit passes" 0 "${script}" main~1 main

new_repo
g commit -q --allow-empty -m "unsigned"
expect "unsigned commit fails" 1 "${script}" main~1 main

new_repo
g commit -q --allow-empty -m "wrong" -m "Signed-off-by: Someone Else <else@example.com>"
expect "sign-off by another person fails" 1 "${script}" main~1 main

new_repo
g commit -q --allow-empty -m "case" -m "Signed-off-by: ada dev <ADA@example.com>"
expect "case differences pass" 0 "${script}" main~1 main

new_repo
g commit -q --allow-empty -s -m "one"
g commit -q --allow-empty -m "two unsigned"
expect "one unsigned among several fails" 1 "${script}" main~2 main

new_repo
g checkout -q -b topic
g commit -q --allow-empty -s -m "topic work"
g checkout -q main
g commit -q --allow-empty -s -m "main work"
g merge -q --no-ff --no-edit topic
expect "merge commit is skipped" 0 "${script}" main~2 main

new_repo
g -c user.name="dependabot[bot]" -c user.email="49699333+dependabot[bot]@users.noreply.github.com" commit -q --allow-empty -m "bot work"
expect "dependabot commit in a dependabot pull request is exempt" 0 env "PR_AUTHOR=dependabot[bot]" "${script}" main~1 main

new_repo
g -c user.name="dependabot[bot]" -c user.email="49699333+dependabot[bot]@users.noreply.github.com" commit -q --allow-empty -m "bot work"
g commit -q --allow-empty -m "human push onto the bot branch"
expect "unsigned human commit in a dependabot pull request fails" 1 env "PR_AUTHOR=dependabot[bot]" "${script}" main~2 main

new_repo
g commit -q --allow-empty -m "human work"
expect "other pull request authors are not exempt" 1 env "PR_AUTHOR=someone" "${script}" main~1 main

new_repo
g commit -q --allow-empty -m "quoted" -m "Signed-off-by: Ada Dev <ada@example.com>" -m "That line above is only quoted text."
expect "sign-off quoted mid-body fails" 1 "${script}" main~1 main

new_repo
g commit -q --allow-empty -m "patch notes" -m "---" -m "Signed-off-by: Ada Dev <ada@example.com>"
expect "trailer block after a --- line is read with --no-divider" 0 "${script}" main~1 main

new_repo
g commit -q --allow-empty -s -m "signed"
expect "unknown base fails" 1 "${script}" deadbeef main

new_repo
g commit -q --allow-empty -s -m "signed"
expect "unknown head fails" 1 "${script}" main~1 deadbeef

new_repo
expect "empty range fails" 1 "${script}" main main

expect "missing arguments exit 2" 2 "${script}"

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
