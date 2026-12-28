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
# Applies lucenaWorkflows’ own GitHub settings; run it by hand from this
# repository once it’s on GitHub. Extra options (e.g. `--dry-run`) go to
# `apply-settings.sh`.
#
#   - While the repository is private, its workflows and actions are only
#     usable from the owner’s other repositories if Actions access allows
#     it (“Accessible from repositories owned by the user”).
#   - The standard rulesets (see `apply-settings.sh`), with `Self Test
#     Result` as `main`’s check: it changes only when an admin merges a pull
#     request whose commits are signed and whose check passed.
#   - The `version:*` labels. Merging a pull request releases it once `Self
#     Test` passes, as a patch unless its label says otherwise, which needs the
#     release App on this repository, with Contents read and
#     write, and its credentials in the `release` environment (`--env-secret
#     RELEASE_APP_CLIENT_ID=<client-id>` and `--env-secret
#     RELEASE_APP_PRIVATE_KEY=@<app>.private-key.pem`).
#   - Only that App and admins can create, move or delete `v*` tags: the full
#     ones (`v1.2.3`), and the major ones (`v1`) that every project’s CI runs
#     and each release moves. The App pushes only tags, so it doesn’t bypass
#     `main`’s rulesets. It’s named below by its App ID, from its settings
#     page.
#
# Check by hand: Settings → Actions → General must not require actions to be
# pinned to a full-length commit SHA. The workflows call this repository’s own
# actions at `v3`, so `Self Test` fails at startup with that requirement on.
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
	--app-id 6029695 \
	--app-tags-only \
	--check "Self Test Result" \
	"$@"
