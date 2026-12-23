#!/usr/bin/env bash
#
# Lucena Workflows
# “tested-run.sh”
# Copyright © 2026 Lucena
# All Rights Reserved
#
# This file is distributed under the University of Illinois Open Source
# License. See LICENSE.md for details.
#
# Checks a release tag, and finds the main-branch run that already tested its
# commit, for the `tested-run` action; run in a checkout of the tag with full
# history. Inputs come from the environment:
#
#   TAG           the tag’s name
#   MAIN          the branch releases come from
#   GH_REPO       owner/name, and GH_TOKEN, a token with `actions: read`
#   WORKFLOW_REF  the calling workflow (`github.workflow_ref`)
#   VERSION_FILE  the version file the tag must match, or empty
#   PACKAGES      `true` if the run must still have its `package-*` artifacts
#   SET_VERSION   the path of `LucenaSetVersion.cmake`
#
# It fails if the tagged commit isn’t on the main branch, or if the tag isn’t
# `v<version>`. Otherwise it prints `run-id=<id>` for `$GITHUB_OUTPUT`, empty
# when the commit still needs testing. A run counts if it’s the same
# workflow’s, on the main branch (a push or a manual run), its `CI Result` job
# passed, and its `lint` job ran: `CI Result` also passes when the tests were
# skipped or deferred to a version bump. Any doubt, a failing API included,
# leaves the ID empty.

set -euo pipefail

: "${TAG:?}" "${MAIN:?}" "${GH_REPO:?}" "${WORKFLOW_REF:?}" "${SET_VERSION:?}"
VERSION_FILE="${VERSION_FILE:-}"
PACKAGES="${PACKAGES:-false}"

sha="$(git rev-parse HEAD)"

if ! git merge-base --is-ancestor "${sha}" "origin/${MAIN}"; then
	echo "::error::${TAG} is on ${sha}, which isn't on ${MAIN}; releases come from ${MAIN} only" >&2
	exit 1
fi

if [ -n "${VERSION_FILE}" ]; then
	version="$(cmake "-DLUCENA_VERSION_FILE=${VERSION_FILE}" -DLUCENA_SHOW=ON -P "${SET_VERSION}" \
		| sed -n 's/^version=//p')"

	if [ "v${version}" != "${TAG}" ]; then
		echo "::error::Tag ${TAG} doesn't match the source's version ${version}" >&2
		exit 1
	fi
fi

untested() {
	echo "::notice::$1; running the tests" >&2
	echo "run-id="
	exit 0
}

# owner/name/.github/workflows/main.yml@refs/tags/v1.2.3
path="${WORKFLOW_REF%%@*}"
path="${path#"${GH_REPO}/"}"

runs="$(gh api "repos/${GH_REPO}/actions/runs?head_sha=${sha}&branch=${MAIN}&per_page=100" --jq \
	".workflow_runs[]
		| select(.path == \"${path}\" and (.event == \"push\" or .event == \"workflow_dispatch\"))
		| .id" 2> /dev/null)" || untested "Couldn't list the runs of ${sha}"

for run in ${runs}; do
	passed="$(gh api --paginate "repos/${GH_REPO}/actions/runs/${run}/jobs?per_page=100" --jq \
		'.jobs[] | select(.conclusion == "success") | .name' 2> /dev/null)" || continue
	grep -Fxq 'CI Result' <<<"${passed}" || continue
	grep -Eq '^lint( / |$)' <<<"${passed}" || continue

	if [ "${PACKAGES}" = "true" ]; then
		packages="$(gh api --paginate "repos/${GH_REPO}/actions/runs/${run}/artifacts?per_page=100" --jq \
			'.artifacts[] | select(.name | startswith("package-")) | .expired' 2> /dev/null)" || continue
		[ -n "${packages}" ] || continue
		! grep -q true <<<"${packages}" || continue
	fi

	echo "::notice::Run ${run} already tested ${sha} on ${MAIN}" >&2
	echo "run-id=${run}"
	exit 0
done

untested "No passing run of ${sha} on ${MAIN}$([ "${PACKAGES}" != "true" ] || echo " that still has its packages")"
