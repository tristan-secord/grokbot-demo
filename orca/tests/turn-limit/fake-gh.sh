#!/usr/bin/env bash
# Fake `gh` for run-tests.sh: `gh pr list --head <branch> ... --jq length` prints 1 when <branch> is in
# $FAKE_PRS (space separated), else 0. FAKE_GH_FAIL=1 makes it fail.
[[ -n "${FAKE_GH_FAIL:-}" ]] && exit 1
head=""; while (($#)); do [[ "$1" == --head ]] && head="$2"; shift; done
for b in ${FAKE_PRS:-}; do [[ "$b" == "$head" ]] && { echo 1; exit 0; }; done
echo 0
