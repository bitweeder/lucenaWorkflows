#!/usr/bin/env bash
#
# Lucena Workflows
# “version-commit.sh”
# Copyright © 2026 Lucena
# All Rights Reserved
#
# This file is distributed under the University of Illinois Open Source
# License. See LICENSE.md for details.
#
# Commits a version change on a branch and, optionally, tags it; run by the
# `version-commit` action in a checkout of <branch> (with full history) whose
# `origin` it can push to. Inputs come from the environment:
#
#   VERSION_FILE  the version file, relative to the repository root
#   BUMP          major, minor or patch; or
#   VERSION       X.Y.Z or X.Y.Z.T; with neither, the current version is kept
#   BRANCH        the branch to commit to and push
#   MESSAGE       the commit message; `{version}` becomes the new version
#   TAG           `true` to tag the result `v<version>` (annotated) and push
#                 the tag after the branch; it fails if the tag exists.
#                 `after-ci` instead adds a `Release-Version: <version>` line
#                 to the commit’s message, for `tag-merge.yml` to tag it once
#                 its tests pass; with nothing to commit, it’s the same as
#                 `true`
#   DRY_RUN       `true` to show the commit and tag without pushing
#   ATTEMPTS      how many times to start over when the push is rejected
#   SET_VERSION   the path of `LucenaSetVersion.cmake`
#
# Each attempt resets to the remote branch, runs LucenaSetVersion.cmake,
# checks that nothing but the files it reports changed, and commits only if
# anything did. A rejected push (the branch moved) starts over from the new
# head rather than rebasing over its version lines. Prints `version=` and
# `sha=` for `$GITHUB_OUTPUT`.

set -euo pipefail

: "${VERSION_FILE:?}" "${BRANCH:?}" "${MESSAGE:?}" "${SET_VERSION:?}"
BUMP="${BUMP:-}"
VERSION="${VERSION:-}"
TAG="${TAG:-false}"
DRY_RUN="${DRY_RUN:-false}"
ATTEMPTS="${ATTEMPTS:-3}"

if [ -n "${BUMP}" ] && [ -n "${VERSION}" ]; then
	echo "::error::Give bump or version, not both"
	exit 1
fi

if [ -n "${VERSION}" ] && ! [[ "${VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
	echo "::error::The version must be X.Y.Z or X.Y.Z.T, not '${VERSION}'"
	exit 1
fi

if [ -n "${BUMP}" ]; then
	mode=("-DLUCENA_BUMP=${BUMP}")
elif [ -n "${VERSION}" ]; then
	mode=("-DLUCENA_SET_VERSION=${VERSION}")
else
	mode=("-DLUCENA_SHOW=ON")
fi

case "${TAG}" in
	true | false | after-ci) ;;
	*) echo "::error::TAG must be true, false or after-ci, not '${TAG}'"; exit 1 ;;
esac

requested_tag="${TAG}"

for attempt in $(seq 1 "${ATTEMPTS}"); do
	TAG="${requested_tag}"
	git fetch origin "${BRANCH}"
	git reset --hard "origin/${BRANCH}"

	out="$(cmake "-DLUCENA_VERSION_FILE=${VERSION_FILE}" "${mode[@]}" -P "${SET_VERSION}")"
	printf '  %s\n' "${out//$'\n'/$'\n'  }"
	version="$(sed -n 's/^version=//p' <<<"${out}")"
	[ -n "${version}" ] || { echo "::error::LucenaSetVersion.cmake printed no version"; exit 1; }
	tag="v${version}"

	if [ "${TAG}" != "false" ] && git ls-remote --exit-code --tags origin "refs/tags/${tag}" > /dev/null; then
		echo "::error::${tag} already exists"
		exit 1
	fi

	# Only the files LucenaSetVersion.cmake reports may change.
	allowed="$(sed -n 's/^file=//p' <<<"${out}")"
	unexpected=""

	while IFS= read -r path; do
		[ -n "${path}" ] || continue
		grep -Fxq -- "${path}" <<<"${allowed}" || unexpected+="${path}"$'\n'
	done < <(git status --porcelain --untracked-files=all | cut -c4-)

	if [ -n "${unexpected}" ]; then
		echo "::error::Unexpected changes:"
		printf '%s' "${unexpected}"
		exit 1
	fi

	if [ -n "$(git status --porcelain)" ]; then
		while IFS= read -r path; do
			if [ -n "${path}" ] && [ -e "${path}" ]; then
				git add -- "${path}"
			fi
		done <<<"${allowed}"
		message=(-m "${MESSAGE//\{version\}/${version}}")
		if [ "${TAG}" = "after-ci" ]; then message+=(-m "Release-Version: ${version}"); fi
		git commit "${message[@]}"
	else
		echo "The version is already ${version}; nothing to commit"
		if [ "${TAG}" = "after-ci" ]; then TAG=true; fi
	fi

	if [ "${TAG}" = "true" ]; then
		# The remote doesn’t have it (checked above), so a local one is stale,
		# e.g. from a dry run.
		git tag -d "${tag}" > /dev/null 2>&1 || true
		git tag -a "${tag}" -m "${GITHUB_REPOSITORY##*/} ${version}"
		git show --stat "${tag}"
	fi

	if [ "${DRY_RUN}" = "true" ]; then
		tagged=""
		if [ "${TAG}" = "true" ]; then tagged=" and tag it ${tag}"; fi
		if [ "${TAG}" = "after-ci" ]; then tagged=", to be tagged ${tag} once its tests pass"; fi
		echo "::notice::Dry run: would push $(git rev-parse --short HEAD) to ${BRANCH}${tagged}"
		echo "version=${version}"
		echo "sha=$(git rev-parse HEAD)"
		exit 0
	fi

	if git push origin "HEAD:refs/heads/${BRANCH}"; then
		# The commit first, so the tag never points at a commit the branch lacks.
		if [ "${TAG}" = "true" ]; then
			git push origin "refs/tags/${tag}"
			echo "::notice::Tagged ${tag}"
		else
			echo "::notice::Version ${version} on ${BRANCH}"
		fi

		echo "version=${version}"
		echo "sha=$(git rev-parse HEAD)"
		exit 0
	fi

	echo "Push rejected (attempt ${attempt}); retrying"

	if [ "${TAG}" = "true" ]; then
		git tag -d "${tag}"
	fi
done

echo "::error::Couldn’t push to ${BRANCH} after ${ATTEMPTS} attempts"
exit 1
