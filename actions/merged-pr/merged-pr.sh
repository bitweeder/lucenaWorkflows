#!/usr/bin/env bash
#
# Lucena Workflows
# “merged-pr.sh”
# Copyright © 2026 Lucena
# All Rights Reserved
#
# This file is distributed under the University of Illinois Open Source
# License. See LICENSE.md for details.
#
# Finds the pull request that a commit on the main branch merged, for the
# `merged-pr` action. Inputs come from the environment:
#
#   SHA       the commit (full SHA: 40 digits, or 64 in a SHA-256 repository)
#   ACTOR     who pushed it (`github.actor`)
#   GH_REPO   owner/name, and GH_TOKEN, a token with `pull-requests: read`
#   ATTEMPTS  how many times to ask (default 4), DELAY seconds apart
#             (default 5): GitHub can associate a merge commit with its pull
#             request a few seconds after the push
#
# Prints, in the form `$GITHUB_OUTPUT` takes:
#   found=true|false
#   number=<n>, labels=<JSON array of names>, base=<base SHA>,
#   head=<the branch’s last commit>   when found
#
# A push by a bot (an actor ending in `[bot]`, such as the release App’s bump
# and release commits) never merges a pull request, so it answers
# `found=false` without asking. So does a commit whose pull requests don’t
# name it as their merge commit (a direct push), and an API that keeps
# failing: callers treat “not found” as “not a merge”.

set -euo pipefail

: "${SHA:?}" "${GH_REPO:?}"
ACTOR="${ACTOR:-}"
ATTEMPTS="${ATTEMPTS:-4}"
DELAY="${DELAY:-5}"

not_found() {
	echo "found=false"
	exit 0
}

if ! [[ "${SHA}" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]]; then
	echo "Not a full commit SHA: '${SHA}'" >&2
	exit 1
fi

if [[ "${ACTOR}" == *"[bot]" ]]; then
	echo "Pushed by ${ACTOR}: not a pull request merge" >&2
	not_found
fi

for attempt in $(seq 1 "${ATTEMPTS}"); do
	if pr="$(gh api "repos/${GH_REPO}/commits/${SHA}/pulls" --jq \
		"[.[] | select(.merge_commit_sha == \"${SHA}\")][0]
			| select(. != null)
			| {number, labels: [.labels[].name], base: .base.sha, head: .head.sha}" 2> /dev/null)"; then
		if [ -n "${pr}" ]; then
			echo "found=true"
			echo "number=$(jq -r .number <<<"${pr}")"
			echo "labels=$(jq -c .labels <<<"${pr}")"
			echo "base=$(jq -r .base <<<"${pr}")"
			echo "head=$(jq -r .head <<<"${pr}")"
			exit 0
		fi

		echo "No pull request merged ${SHA} (attempt ${attempt})" >&2
	else
		echo "The API failed (attempt ${attempt})" >&2
	fi

	if [ "${attempt}" -lt "${ATTEMPTS}" ]; then
		sleep "${DELAY}"
	fi
done

not_found
