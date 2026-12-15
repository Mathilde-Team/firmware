#!/usr/bin/env bash
# Tests for tools/ci/scrub.sh --history in a throwaway repository: the commit range ends at SCRUB_HEAD, so the merge
# commit GitHub makes for a pull request run (refs/pull/N/merge, the opener's own address) is not checked, while the
# pull request's commits are. No private term list is read: SCRUB_PATTERNS_FILE points at nothing.
set -uo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO=$(cd "$HERE/.." && pwd)
SCRUB=$REPO/tools/ci/scrub.sh

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); echo "ok   - $1"; }
ko() { FAIL=$((FAIL + 1)); echo "FAIL - $1"; }

export HOME=$WORK XDG_CONFIG_HOME=$WORK/config SCRUB_PATTERNS='' SCRUB_PATTERNS_FILE=$WORK/no-such-list
unset SCRUB_HEAD SCRUB_BASE SCRUB_ALLOW
R=$WORK/repo
git init -q -b main "$R"
g() { git -C "$R" -c commit.gpgsign=false "$@"; }
as() { # NAME EMAIL -- git args: commit as that author and committer
    local n=$1 e=$2; shift 2
    GIT_AUTHOR_NAME=$n GIT_AUTHOR_EMAIL=$e GIT_COMMITTER_NAME=$n GIT_COMMITTER_EMAIL=$e g "$@"
}
NOREPLY='12345+contributor@users.noreply.github.com'

echo base >"$R/a.txt"
as 'Base Author' base@example.com add a.txt && as 'Base Author' base@example.com commit -qm base
BASE=$(g rev-parse HEAD)
as 'Base Author' base@example.com checkout -qb pr
echo change >>"$R/a.txt"
as Contributor "$NOREPLY" commit -qam 'feat: a change'
PRHEAD=$(g rev-parse HEAD)
# main moves on, then the test-run merge commit as GitHub makes it, with the opener's account address
as 'Base Author' base@example.com checkout -q main
echo other >"$R/b.txt"
as Maintainer 67890+maintainer@users.noreply.github.com add b.txt
as Maintainer 67890+maintainer@users.noreply.github.com commit -qm 'docs: other'
as Contributor contributor@example.com merge -q --no-ff -m 'Merge into the run' pr

# expect NAME RC TEXT [VAR=VAL...]: scrub --history (SCRUB_BASE=the base commit, plus the given variables) exits with
# RC and prints TEXT
expect() {
    local name=$1 want=$2 text=$3 out rc
    shift 3
    out=$(cd "$R" && env SCRUB_BASE="$BASE" "$@" bash "$SCRUB" --history 2>&1)
    rc=$?
    if [ "$rc" = "$want" ] && grep -qF -- "$text" <<<"$out"; then ok "$name"; else ko "$name (rc=$rc): $out"; fi
}

expect "HEAD: the merge commit's identity is a finding" 1 'identity not allowed: Contributor <contributor@example.com>'
expect "SCRUB_HEAD=the pull request's head: clean" 0 "history $BASE..$PRHEAD" SCRUB_HEAD="$PRHEAD"

as 'Base Author' base@example.com checkout -q pr
echo more >>"$R/a.txt"
as Contributor contributor@example.com commit -qam 'feat: from a private address'
expect "a pull request commit with an address outside the list is still a finding" 1 'identity not allowed' \
    SCRUB_HEAD="$(g rev-parse HEAD)"
expect "unknown SCRUB_HEAD: usage error" 2 'SCRUB_HEAD no-such-ref not found' SCRUB_HEAD=no-such-ref

echo "scrub_test: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
