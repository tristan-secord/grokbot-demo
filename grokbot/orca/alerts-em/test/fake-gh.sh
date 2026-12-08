#!/usr/bin/env bash
# Fake `gh` for run-tests.sh: `gh pr list --head <branch> --state merged ...` prints a PR url when
# <branch> is listed in $FAKE_MERGED (space separated), else nothing.
head=""; while (($#)); do [[ "$1" == --head ]] && head="$2"; shift; done
for b in ${FAKE_MERGED:-}; do [[ "$b" == "$head" ]] && echo "https://github.com/x/y/pull/7"; done
exit 0
