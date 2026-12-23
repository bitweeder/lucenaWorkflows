#!/usr/bin/env bash
#
# Lucena Workflows
# “tested-branch.sh”
# Copyright © 2026 Lucena
# All Rights Reserved
#
# This file is distributed under the University of Illinois Open Source
# License. See LICENSE.md for details.
#
# Finds the run that already tested a main-branch commit’s files on the pull
# request’s own branch, for the `tested-branch` action; run in a checkout of
# the commit with full history. Inputs come from the environment:
#
#   ACTOR         who pushed the commit (`github.actor`)
#   GH_REPO       owner/name, and GH_TOKEN, a token with `contents: read`,
#                 `pull-requests: read` and `actions: read`
#   WORKFLOW      the workflow that tests branches, e.g.
#                 `.github/workflows/develop.yml`
#   VERSION_FILE  the version file, relative to the repository root; without
#                 it, a version bump is always tested
#   SET_VERSION   the path of `LucenaSetVersion.cmake`
#   ATTEMPTS, DELAY  passed to `merged-pr.sh`
#
# Prints `run-id=<id>` for `$GITHUB_OUTPUT`, empty when the commit still needs
# testing. A run counts when all of these hold:
#   - the commit merged a pull request, or it’s a bot’s version bump directly
#     on top of one that did, changing only the files LucenaSetVersion.cmake
#     reports
#   - it isn’t a release (`Release-Version: ` in its message), whose own run
#     builds the packages
#   - the merge’s files are identical to the pull request’s last commit’s; they
#     aren’t if the main branch had moved on since the branch was tested
#   - WORKFLOW really tested that last commit and passed (`run-passed.sh`), on
#     a push or by hand, in this repository, so a fork’s runs don’t count
# Any doubt, a failing API included, leaves the ID empty.

set -euo pipefail

: "${GH_REPO:?}" "${WORKFLOW:?}" "${SET_VERSION:?}"
ACTOR="${ACTOR:-}"
VERSION_FILE="${VERSION_FILE:-}"
actions="$(cd "$(dirname "$0")/.." && pwd)"

untested() {
	echo "::notice::$1; running the tests" >&2
	echo "run-id="
	exit 0
}

if [[ "$(git log -1 --format=%B)" == *"Release-Version: "* ]]; then
	untested "This commit is a release"
fi

merge="$(git rev-parse HEAD)"

# `merged-pr.sh` never takes a bot’s push for a merge, so look below it.
if [[ "${ACTOR}" == *"[bot]" ]]; then
	[ -n "${VERSION_FILE}" ] || untested "No version file to check ${ACTOR}'s commit against"
	parents="$(git log -1 --format=%P)"
	[[ "${parents}" =~ ^[0-9a-f]+$ ]] || untested "${ACTOR}'s commit isn't a version bump"
	merge="${parents}"

	allowed="$(cmake "-DLUCENA_VERSION_FILE=${VERSION_FILE}" -DLUCENA_SHOW=ON -P "${SET_VERSION}" \
		| sed -n 's/^file=//p')" || untested "Couldn't read ${VERSION_FILE}"
	changed="$(git -c core.quotePath=false diff --name-only --no-renames "${merge}" HEAD)"
	[ -n "${changed}" ] || untested "${ACTOR}'s commit changes nothing"

	while IFS= read -r path; do
		grep -Fxq -- "${path}" <<<"${allowed}" || untested "${ACTOR}'s commit changes ${path}"
	done <<<"${changed}"
fi

pr="$(SHA="${merge}" ACTOR='' bash "${actions}/merged-pr/merged-pr.sh")" \
	|| untested "Couldn't look up ${merge}'s pull request"
number="$(sed -n 's/^number=//p' <<<"${pr}")"
head="$(sed -n 's/^head=//p' <<<"${pr}")"
[ -n "${number}" ] || untested "No pull request merged ${merge}"
[[ "${head}" =~ ^[0-9a-f]+$ ]] || untested "#${number} has no last commit"

# Through the API: the branch may be deleted, and the checkout lacks it.
head_tree="$(gh api "repos/${GH_REPO}/git/commits/${head}" --jq .tree.sha 2> /dev/null)" \
	|| untested "Couldn't read #${number}'s last commit"

if [ "${head_tree}" != "$(git rev-parse "${merge}^{tree}")" ]; then
	untested "The merge of #${number} differs from its branch"
fi

runs="$(gh api "repos/${GH_REPO}/actions/runs?head_sha=${head}&per_page=100" --jq \
	".workflow_runs[]
		| select(.path == \"${WORKFLOW}\" and (.event == \"push\" or .event == \"workflow_dispatch\"))
		| .id" 2> /dev/null)" || untested "Couldn't list the runs of #${number}'s last commit"

for run in ${runs}; do
	if bash "${actions}/tested-run/run-passed.sh" "${run}"; then
		echo "::notice::Run ${run} already tested these files on #${number}'s branch" >&2
		echo "run-id=${run}"
		exit 0
	fi
done

untested "No passing run of ${WORKFLOW} for #${number}'s last commit"
