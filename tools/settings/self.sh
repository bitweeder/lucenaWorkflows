#!/usr/bin/env bash
#
# Lucena Workflows
# “tools/settings/self.sh”
# Copyright © 2026 Lucena
# All Rights Reserved
#
# This file is distributed under the University of Illinois Open Source
# License. See LICENSE.md for details.
#
# Applies lucenaWorkflows' own GitHub settings; run it by hand from this
# repository once it's on GitHub. Extra options (e.g. `--dry-run`) go to
# `apply-settings.sh`.
#
#   - While the repository is private, its workflows and actions are only
#     usable from the owner's other repositories if Actions access allows
#     it ("Accessible from repositories owned by the user").
#   - The standard rulesets (see `apply-settings.sh`), with `Self Test
#     Result` as `main`'s check: signed commits and pull requests, which an
#     admin can bypass, and no force pushes or deletions at all. No version
#     labels: this repository is versioned by hand with `tools/release.sh`.
#   - Full release tags (`v1.2.3`) can't be moved or deleted. Major tags
#     (`v1`) aren't protected, because each release moves one.
#
# Check by hand: Settings → Actions → General must not require actions to be
# pinned to a full-length commit SHA. The workflows call this repository's own
# actions at `v2`, so `Self Test` fails at startup with that requirement on.
# The same goes for every repository that calls these workflows.

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"
visibility="$(gh api "repos/${repo}" --jq .visibility)"
dry_run=false

for arg in "$@"; do
	if [ "${arg}" = "--dry-run" ]; then dry_run=true; fi
done

if [ "${visibility}" = "private" ]; then
	echo "Private: letting the owner's other repositories use its workflows"

	if [ "${dry_run}" = "true" ]; then
		echo "+ gh api -X PUT repos/${repo}/actions/permissions/access -f access_level=user"
	else
		gh api --silent -X PUT "repos/${repo}/actions/permissions/access" -f access_level=user
	fi
else
	echo "${visibility^}: other repositories can use its workflows already"
fi

"${here}/apply-settings.sh" \
	--repo "${repo}" \
	--no-labels \
	--no-app \
	--check "Self Test Result" \
	--tag-pattern 'refs/tags/v*.*.*' \
	--no-tag-creation \
	"$@"
