#!/usr/bin/env bash
#
# Lucena Workflows
# “tools/release.sh”
# Copyright © 2026 Lucena
# All Rights Reserved
#
# This file is distributed under the University of Illinois Open Source
# License. See LICENSE.md for details.
#
# Usage: tools/release.sh X.Y.Z [--dry-run]
#
# Releases lucenaWorkflows: tags `main`’s head `vX.Y.Z` and moves the major
# tag `vX` to it, which is what consumers pin (`@v3`). Run it by hand from an
# up-to-date `main` whose `Self Test` passed. A new major version (anything
# that breaks a caller: a renamed input, a changed default, a removed
# workflow) starts a new major tag; callers move to it deliberately.
#
# Pushing the tag starts `release.yml`, which drafts the release. Merging a
# pull request does all of this without the script, once `Self Test` passes on
# `main`, unless it’s labeled `version:none`.

set -euo pipefail

version="${1:-}"
dry_run="${2:-}"

if ! [[ "${version}" =~ ^([0-9]+)\.[0-9]+\.[0-9]+$ ]]; then
	echo "usage: $0 X.Y.Z [--dry-run]" >&2
	exit 2
fi

major="v${BASH_REMATCH[1]}"
tag="v${version}"

# `--force`, because each release moves the major tag, on GitHub only when
# `tag-merge.yml` makes it, and Git won’t otherwise update a tag it already has.
git fetch --force origin main --tags
[ "$(git rev-parse --abbrev-ref HEAD)" = "main" ] || { echo "Not on main" >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "The working tree isn't clean" >&2; exit 1; }
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "main isn't origin/main" >&2; exit 1; }

if git rev-parse -q --verify "refs/tags/${tag}" > /dev/null; then
	echo "${tag} already exists" >&2
	exit 1
fi

echo "Tagging $(git rev-parse --short HEAD) ${tag} and moving ${major}"

if [ "${dry_run}" = "--dry-run" ]; then
	exit 0
fi

git tag -a "${tag}" -m "lucenaWorkflows ${version}"
git tag -fa "${major}" -m "lucenaWorkflows ${version}"
git push origin "refs/tags/${tag}"
git push --force origin "refs/tags/${major}"
