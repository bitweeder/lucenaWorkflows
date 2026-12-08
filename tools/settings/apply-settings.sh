#!/usr/bin/env bash
#
# Lucena Workflows
# “apply-settings.sh”
# Copyright © 2026 Lucena
# All Rights Reserved
#
# This file is distributed under the University of Illinois Open Source
# License. See LICENSE.md for details.
#
# Applies the GitHub settings that lucenaWorkflows' reusable workflows expect
# to a repository, with `gh`. Settings aren't files, so this is how they're
# shared; run it by hand, from the repository's directory or with `--repo`,
# as someone who administers the repository. It's idempotent: run it again
# after changing an option. `--dry-run` prints every call instead of making
# it.
#
# Usage: apply-settings.sh [options]
#
#   --repo OWNER/NAME        default: the repository `gh repo view` finds
#   --dry-run                print the calls without making them
#   --app-id ID              the release GitHub App (`bump-version.yml`,
#                            `tag-release.yml`), which the rulesets let bypass
#                            them, by its numeric App ID (on its settings
#                            page). Prefer it: it never changes, and needs no
#                            lookup.
#   --app-slug SLUG          the same App by its slug, looked up through the
#                            API; instead of --app-id. The slug is lowercase
#                            and hyphenated, as in its settings URL
#                            (github.com/settings/apps/SLUG) and its bot's
#                            login (SLUG[bot]), not its display name. A private
#                            App usually can't be looked up with `gh`'s own
#                            login, even by its owner; use --app-id for one.
#   --check NAME             a status check the default branch requires;
#                            repeatable; default `CI Result`
#   --no-labels              skip the `version:*` labels
#   --no-branch-ruleset      skip the default branch's ruleset
#   --require-pr             the default branch also requires pull requests
#   --admin-bypass MODE      let repository admins bypass both rulesets:
#                            `always`, `pull_request` (only when merging a
#                            pull request) or `none` (default)
#   --no-tag-ruleset         skip the release tag ruleset
#   --tag-pattern PATTERN    the tags it protects; default `refs/tags/v*`
#   --no-tag-creation        let anyone with write access create those tags
#                            (by default only the App and bypassers can)
#   --pages                  publish GitHub Pages from Actions
#                            (`doxygen-pages.yml`)
#   --var NAME=VALUE         set an Actions variable; repeatable
#   --secret NAME=VALUE      set an Actions secret; `NAME=@FILE` reads it
#                            from a file; repeatable
#   --delete-branch-on-merge delete pull request branches once merged
#
# What stays manual:
#   - creating the release App (Contents: read and write; no webhook) and
#     installing it on the repository, or on all repositories once. One App
#     serves every project: its name doesn't matter, only where it's
#     installed, the secrets each repository holds, and the rulesets' bypass
#     lists (which name it by ID). In an organization, organization secrets
#     replace the per-repository ones.
#   - storing its client ID and private key as the secrets the workflows
#     name (e.g. `--secret RELEASE_APP_CLIENT_ID=Iv23… --secret
#     RELEASE_APP_PRIVATE_KEY=@app.private-key.pem`)
#   - removing classic branch protection that duplicates the ruleset: classic
#     protection can't let an App bypass required checks

set -euo pipefail

repo=""
dry_run=false
app_slug=""
app_id=""
checks=()
labels=true
branch_ruleset=true
require_pr=false
admin_bypass=none
tag_ruleset=true
tag_pattern="refs/tags/v*"
tag_creation=true
pages=false
vars=()
secrets=()
delete_branch=false

usage() {
	sed -n '/^# Usage:/,/^# What stays manual:/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
	exit "${1:-0}"
}

while [ $# -gt 0 ]; do
	case "$1" in
		--repo) repo="$2"; shift 2 ;;
		--dry-run) dry_run=true; shift ;;
		--app-slug) app_slug="$2"; shift 2 ;;
		--app-id) app_id="$2"; shift 2 ;;
		--check) checks+=("$2"); shift 2 ;;
		--no-labels) labels=false; shift ;;
		--no-branch-ruleset) branch_ruleset=false; shift ;;
		--require-pr) require_pr=true; shift ;;
		--admin-bypass) admin_bypass="$2"; shift 2 ;;
		--no-tag-ruleset) tag_ruleset=false; shift ;;
		--tag-pattern) tag_pattern="$2"; shift 2 ;;
		--no-tag-creation) tag_creation=false; shift ;;
		--pages) pages=true; shift ;;
		--var) vars+=("$2"); shift 2 ;;
		--secret) secrets+=("$2"); shift 2 ;;
		--delete-branch-on-merge) delete_branch=true; shift ;;
		-h | --help) usage 0 ;;
		*) echo "Unknown option: $1" >&2; usage 2 ;;
	esac
done

if [ -n "${app_slug}" ] && [ -n "${app_id}" ]; then
	echo "Give --app-slug or --app-id, not both" >&2
	exit 2
fi

if [ -n "${app_id}" ] && ! [[ "${app_id}" =~ ^[0-9]+$ ]]; then
	echo "--app-id takes the numeric App ID, not '${app_id}'" >&2
	exit 2
fi

case "${admin_bypass}" in
	always | pull_request | none) ;;
	*) echo "--admin-bypass must be always, pull_request or none" >&2; exit 2 ;;
esac

if [ ${#checks[@]} -eq 0 ]; then
	checks=("CI Result")
fi

command -v gh > /dev/null || { echo "This needs the GitHub CLI, gh" >&2; exit 1; }
command -v jq > /dev/null || { echo "This needs jq" >&2; exit 1; }

if [ -z "${repo}" ]; then
	repo="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"
fi

echo "Repository: ${repo}"

# Runs a command, or prints it on a dry run.
run() {
	if [ "${dry_run}" = "true" ]; then
		printf '+'
		printf ' %q' "$@"
		printf '\n'
	else
		"$@"
	fi
}

# Runs `gh api` with a JSON body, or prints both on a dry run.
run_api_body() {
	local body="$1"
	shift

	if [ "${dry_run}" = "true" ]; then
		printf '+ gh api'
		printf ' %q' "$@"
		printf ' --input - <<\n'
		jq . <<<"${body}" | sed 's/^/    /'
	else
		gh api --silent "$@" --input - <<<"${body}"
	fi
}

# The App's ID, for the rulesets' bypass lists.
bypass_actors='[]'

if [ -n "${app_slug}" ]; then
	if ! app_id="$(gh api "/apps/${app_slug}" --jq .id)"; then
		cat >&2 <<MESSAGE
Couldn't look up a GitHub App with the slug '${app_slug}'. If it's a private
App, that's expected: GitHub only answers for a private App's slug to a
personal access token or an installation token, not to gh's own login, even
the App owner's. Pass its numeric App ID, from its settings page, with
--app-id instead.

Otherwise, check the slug: it's lowercase and hyphenated, and isn't
necessarily the App's display name. It's the last part of the App's settings
URL (github.com/settings/apps/<slug>), and its bot signs its commits as
<slug>[bot].
MESSAGE
		exit 1
	fi

	echo "App ${app_slug}: ${app_id}"
elif [ -n "${app_id}" ]; then
	echo "App ID: ${app_id}"
fi

if [ -n "${app_id}" ]; then
	bypass_actors="$(jq -n --argjson id "${app_id}" \
		'[{actor_id: $id, actor_type: "Integration", bypass_mode: "always"}]')"
elif [ "${branch_ruleset}" = "true" ] || [ "${tag_ruleset}" = "true" ]; then
	echo "Warning: no --app-slug or --app-id, so the release App can't bypass the rulesets" >&2
fi

if [ "${admin_bypass}" != "none" ]; then
	# 5 is the repository admin role.
	bypass_actors="$(jq --arg mode "${admin_bypass}" \
		'. + [{actor_id: 5, actor_type: "RepositoryRole", bypass_mode: $mode}]' \
		<<<"${bypass_actors}")"
fi

# Creates the named ruleset, or replaces it if it exists.
apply_ruleset() {
	local name="$1" body="$2" id

	id="$(gh api "repos/${repo}/rulesets?includes_parents=false" \
		--jq ".[] | select(.name == \"${name}\") | .id" | head -1)"

	if [ -n "${id}" ]; then
		echo "Updating ruleset '${name}' (${id})"
		run_api_body "${body}" -X PUT "repos/${repo}/rulesets/${id}"
	else
		echo "Creating ruleset '${name}'"
		run_api_body "${body}" -X POST "repos/${repo}/rulesets"
	fi
}

if [ "${labels}" = "true" ]; then
	echo "Labels"
	run gh label create "version:major" --repo "${repo}" --force \
		--color "b60205" --description "Merging bumps the major version"
	run gh label create "version:minor" --repo "${repo}" --force \
		--color "fbca04" --description "Merging bumps the minor version"
	run gh label create "version:none" --repo "${repo}" --force \
		--color "c5def5" --description "Merging leaves the version alone"
fi

if [ "${branch_ruleset}" = "true" ]; then
	checks_json="$(printf '%s\n' "${checks[@]}" | jq -R . | jq -s '[.[] | {context: .}]')"
	body="$(jq -n \
		--argjson bypass "${bypass_actors}" \
		--argjson checks "${checks_json}" \
		--argjson require_pr "${require_pr}" \
		'{
			name: "default branch",
			target: "branch",
			enforcement: "active",
			conditions: {ref_name: {include: ["~DEFAULT_BRANCH"], exclude: []}},
			bypass_actors: $bypass,
			rules: ([
				{type: "deletion"},
				{type: "non_fast_forward"},
				{type: "required_status_checks", parameters: {
					strict_required_status_checks_policy: false,
					required_status_checks: $checks
				}}
			] + (if $require_pr then [{type: "pull_request", parameters: {
				required_approving_review_count: 0,
				dismiss_stale_reviews_on_push: false,
				require_code_owner_review: false,
				require_last_push_approval: false,
				required_review_thread_resolution: false
			}}] else [] end))
		}')"
	apply_ruleset "default branch" "${body}"
fi

if [ "${tag_ruleset}" = "true" ]; then
	body="$(jq -n \
		--argjson bypass "${bypass_actors}" \
		--arg pattern "${tag_pattern}" \
		--argjson creation "${tag_creation}" \
		'{
			name: "release tags",
			target: "tag",
			enforcement: "active",
			conditions: {ref_name: {include: [$pattern], exclude: []}},
			bypass_actors: $bypass,
			rules: ([{type: "deletion"}, {type: "non_fast_forward"}, {type: "update"}]
				+ (if $creation then [{type: "creation"}] else [] end))
		}')"
	apply_ruleset "release tags" "${body}"
fi

if [ "${pages}" = "true" ]; then
	if gh api "repos/${repo}/pages" > /dev/null 2>&1; then
		echo "Pages: building from Actions"
		run gh api --silent -X PUT "repos/${repo}/pages" -f build_type=workflow
	else
		echo "Pages: enabling, building from Actions"
		run gh api --silent -X POST "repos/${repo}/pages" -f build_type=workflow
	fi
fi

for assignment in "${vars[@]+"${vars[@]}"}"; do
	name="${assignment%%=*}"
	value="${assignment#*=}"
	echo "Variable ${name}"
	run gh variable set "${name}" --repo "${repo}" --body "${value}"
done

for assignment in "${secrets[@]+"${secrets[@]}"}"; do
	name="${assignment%%=*}"
	value="${assignment#*=}"
	echo "Secret ${name}"

	if [ "${value:0:1}" = "@" ]; then
		if [ "${dry_run}" = "true" ]; then
			echo "+ gh secret set ${name} --repo ${repo} < ${value:1}"
		else
			gh secret set "${name}" --repo "${repo}" < "${value:1}"
		fi
	elif [ "${dry_run}" = "true" ]; then
		echo "+ gh secret set ${name} --repo ${repo} --body <value>"
	else
		gh secret set "${name}" --repo "${repo}" --body "${value}"
	fi
done

if [ "${delete_branch}" = "true" ]; then
	echo "Delete branches on merge"
	run gh repo edit "${repo}" --delete-branch-on-merge
fi

echo "Done"
