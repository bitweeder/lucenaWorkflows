#!/usr/bin/env bash
#
# Lucena Workflows
# “run-passed.sh”
# Copyright © 2026 Lucena
# All Rights Reserved
#
# This file is distributed under the University of Illinois Open Source
# License. See LICENSE.md for details.
#
# Usage: run-passed.sh <run ID>
#
# Succeeds when a workflow run really tested its commit: its `CI Result` job
# passed, and its `lint` job ran and passed, since `CI Result` also passes
# when the tests were skipped or deferred to a version bump. A skipped `build`
# job counts as no: a private repository may lint without testing
# (`skip-private-tests` in `changes.yml`). So does a failing API. Shared by `tested-run.sh` and `tested-branch.sh`; needs
# GH_REPO, and GH_TOKEN with `actions: read`.

set -euo pipefail

: "${1:?}" "${GH_REPO:?}"

jobs="$(gh api --paginate "repos/${GH_REPO}/actions/runs/$1/jobs?per_page=100" --jq \
	'.jobs[] | "\(.conclusion) \(.name)"' 2> /dev/null)" || exit 1

grep -Fxq 'success CI Result' <<<"${jobs}" \
	&& grep -Eq '^success lint( / |$)' <<<"${jobs}" \
	&& ! grep -Eq '^skipped build( / |$)' <<<"${jobs}"
