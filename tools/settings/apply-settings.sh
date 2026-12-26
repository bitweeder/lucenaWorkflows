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
# Applies the GitHub settings that lucenaWorkflows’ reusable workflows expect
# to a repository, with `gh`. Settings aren’t files, so this is how they’re
# shared; run it by hand, from the repository’s directory or with `--repo`,
# as someone who administers the repository. It’s idempotent: run it again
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
#                            (github.com/settings/apps/SLUG) and its bot’s
#                            login (SLUG[bot]), not its display name. A private
#                            App usually can’t be looked up with `gh`’s own
#                            login, even by its owner; use --app-id for one.
#   --app-tags-only          let the App bypass “Release Tags” but not “Merge
#                            Hygiene”, for a repository where it only pushes
#                            tags (`tag-merge.yml` with `version-from: tags`)
#   --no-app                 the repository has no release App (it doesn’t
#                            bump versions or tag releases through one), so
#                            don’t warn that none was given
#   --check NAME             a status check the default branch requires,
#                            from GitHub Actions; repeatable; default
#                            `CI Result`
#   --approvals N            approving reviews a pull request needs; default 1
#   --no-pull-request        don’t require pull requests
#   --no-signatures          don’t require signed commits
#   --no-labels              skip the `version:*` labels
#   --no-branch-ruleset      skip both default-branch rulesets
#   --admin-bypass MODE      let repository admins bypass “Merge Hygiene” and
#                            “Release Tags”: `always` (default), `pull_request`
#                            (only when merging a pull request) or `none`
#   --no-tag-ruleset         skip “Release Tags”
#   --tag-pattern PATTERN    the tags it protects; default `refs/tags/v*`
#   --no-tag-creation        let anyone with write access create those tags
#                            (by default only the App and bypassers can)
#   --pages                  publish GitHub Pages from Actions
#                            (`doxygen-pages.yml`); on a private repository,
#                            only with --private-pages
#   --private-pages          let --pages publish a private repository’s site,
#                            which is public all the same (it needs a paid
#                            plan); without it, a private repository’s site is
#                            unpublished. The docs are deployed there only if
#                            the caller of `doxygen-pages.yml` also sets
#                            `private-pages`
#   --pages-homepage         make the Pages URL the repository’s website while
#                            the site is published, and clear it once it isn’t
#   --var NAME=VALUE         set an Actions variable; repeatable
#   --secret NAME=VALUE      set an Actions secret; `NAME=@FILE` reads it
#                            from a file; repeatable
#   --description TEXT       set the repository’s description
#   --homepage URL           set the repository’s website (e.g. its Pages URL)
#   --no-delete-branch-on-merge
#                            leave “automatically delete head branches” alone
#                            (by default it’s turned on); the old
#                            --delete-branch-on-merge is accepted and does
#                            nothing
#   --wiki                   leave the wiki alone (by default it’s turned off)
#   --projects               leave Projects alone (by default it’s turned off)
#   --no-security            leave security settings alone (by default:
#                            Dependabot alerts and security updates, and
#                            secret scanning with push protection, which a
#                            private repository may not have)
#   --vulnerability-reporting
#                            turn on private vulnerability reporting (public
#                            repositories only)
#   --no-workflow-permissions
#                            leave the Actions token defaults alone (by
#                            default `GITHUB_TOKEN` gets read-only access, and
#                            Actions can’t approve pull requests; every
#                            workflow states the permissions it needs)
#   --visibility public|private
#                            make the repository public or private first, then
#                            apply everything else as it fits the new
#                            visibility (see “Changing visibility” below)
#   --yes                    don’t ask before changing the visibility
#
# The rulesets, as lucenaBAL first set them up:
#   - “Merge Hygiene” on the default branch: signed commits; the checks, from
#     GitHub Actions only (so no other integration can report them), required
#     on a pull request’s own head but not up to date with the branch, since
#     every merge is followed by a version bump commit that would otherwise
#     make every other pull request stale; a pull request with an approval.
#     The release App bypasses it (its bump and release commits are pushed
#     directly, unsigned), and so do admins (a sole maintainer can’t approve
#     their own pull request). With --app-tags-only the App doesn’t.
#   - “No force pushes or deletions” on the default branch, with no bypass
#     at all, so not even the App or an admin can rewrite or delete it. That’s
#     why it’s a separate ruleset.
#   - “Release Tags”: release tags can’t be moved or deleted, and, unless
#     --no-tag-creation, only the App and admins can create them.
# Each is updated in place when it exists. Earlier versions of this script
# made “default branch” and “release tags”: the first is deleted once the new
# ones exist, and the second is renamed.
#
# Since v2 it also sets, unless an option above says not to, the repository
# settings every Lucena project shares: head branches deleted once merged; no
# wiki or Projects; Dependabot alerts and security updates, and secret
# scanning with push protection; and a read-only `GITHUB_TOKEN` by default
# that can’t approve pull requests. v1 changed none of these unless asked.
#
# Public and private repositories. The script reads the repository’s
# visibility (`internal` counts as private) and its owner’s plan (`free`,
# `pro`, `team`, …; `unknown` when it can’t see it, as for someone else’s
# account or an organization it doesn’t administer) and applies only what
# GitHub offers there, saying what it skips:
#
#   setting                     public   private, Free   private, paid plan
#   rulesets                    yes      no              yes
#   Pages (--pages)             yes      no              --private-pages only;
#                                                        the site is public
#   secret scanning, push       yes      no              organizations with
#   protection                                           Secret Protection only
#   --vulnerability-reporting   yes      no              no
#   everything else             yes      yes             yes
#
# An unknown plan counts as paid, with a warning, so a call the plan doesn’t
# cover fails visibly. On a Free plan, GitHub keeps a private repository’s
# rulesets but doesn’t enforce them.
#
# Changing visibility. Run the script again after any change; it converges
# either way. Going public adds the rulesets, Pages, secret scanning and
# vulnerability reporting that the new visibility allows. Going private
# unpublishes the Pages site (its docs would stay public otherwise) unless
# --private-pages, clears a --pages-homepage website, and leaves the rest
# to GitHub, which turns off secret scanning and vulnerability reporting by
# itself. `--visibility` makes the change and then does all of that in one
# run; it asks first, since going public publishes the whole history, and
# going private loses the repository’s stars and watchers. GitHub’s `public`
# event lets a workflow notice the change to public (`visibility-changed.yml`
# opens an issue saying to run this script); nothing fires on a change to
# private. Applying the settings from a workflow would need an App with
# Administration: write, far more than the release App should hold, so that
# stays a manual step.
#
# What stays manual:
#   - creating the release App (Contents: read and write; no webhook) and
#     installing it on the repository, or on all repositories once. One App
#     serves every project: its name doesn’t matter, only where it’s
#     installed, the secrets each repository holds, and the rulesets’ bypass
#     lists (which name it by ID). In an organization, organization secrets
#     replace the per-repository ones.
#   - storing its client ID and private key as the secrets the workflows
#     name (e.g. `--secret RELEASE_APP_CLIENT_ID=Iv23… --secret
#     RELEASE_APP_PRIVATE_KEY=@app.private-key.pem`)
#   - removing classic branch protection that duplicates the ruleset: classic
#     protection can’t let an App bypass required checks

set -euo pipefail

repo=""
dry_run=false
app_slug=""
app_id=""
app_tags_only=false
no_app=false
checks=()
labels=true
branch_ruleset=true
pull_request=true
approvals=1
signatures=true
admin_bypass=always
tag_ruleset=true
tag_pattern="refs/tags/v*"
tag_creation=true
pages=false
private_pages=false
pages_homepage=false
new_visibility=""
yes=false
vars=()
secrets=()
description=""
description_set=false
homepage=""
homepage_set=false
delete_branch=true
wiki=false
projects=false
security=true
vulnerability_reporting=false
workflow_permissions=true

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
		--app-tags-only) app_tags_only=true; shift ;;
		--no-app) no_app=true; shift ;;
		--check) checks+=("$2"); shift 2 ;;
		--no-labels) labels=false; shift ;;
		--no-branch-ruleset) branch_ruleset=false; shift ;;
		--approvals) approvals="$2"; shift 2 ;;
		--no-pull-request) pull_request=false; shift ;;
		--no-signatures) signatures=false; shift ;;
		--admin-bypass) admin_bypass="$2"; shift 2 ;;
		--no-tag-ruleset) tag_ruleset=false; shift ;;
		--tag-pattern) tag_pattern="$2"; shift 2 ;;
		--no-tag-creation) tag_creation=false; shift ;;
		--pages) pages=true; shift ;;
		--private-pages) private_pages=true; shift ;;
		--pages-homepage) pages_homepage=true; shift ;;
		--visibility) new_visibility="$2"; shift 2 ;;
		--yes) yes=true; shift ;;
		--var) vars+=("$2"); shift 2 ;;
		--secret) secrets+=("$2"); shift 2 ;;
		--description) description="$2"; description_set=true; shift 2 ;;
		--homepage) homepage="$2"; homepage_set=true; shift 2 ;;
		--delete-branch-on-merge) delete_branch=true; shift ;;
		--no-delete-branch-on-merge) delete_branch=false; shift ;;
		--wiki) wiki=true; shift ;;
		--projects) projects=true; shift ;;
		--no-security) security=false; shift ;;
		--vulnerability-reporting) vulnerability_reporting=true; shift ;;
		--no-workflow-permissions) workflow_permissions=false; shift ;;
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

if [ "${app_tags_only}" = "true" ] && [ -z "${app_slug}${app_id}" ]; then
	echo "--app-tags-only needs the App: give --app-id or --app-slug" >&2
	exit 2
fi

if ! [[ "${approvals}" =~ ^[0-9]+$ ]]; then
	echo "--approvals takes a number, not '${approvals}'" >&2
	exit 2
fi

case "${admin_bypass}" in
	always | pull_request | none) ;;
	*) echo "--admin-bypass must be always, pull_request or none" >&2; exit 2 ;;
esac

case "${new_visibility}" in
	"" | public | private) ;;
	*) echo "--visibility must be public or private" >&2; exit 2 ;;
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

# What GitHub offers depends on the visibility and the owner’s plan.
repo_info="$(gh api "repos/${repo}" \
	--jq '[.visibility, .owner.type, .owner.login, (.homepage // "")] | @tsv')"
IFS=$'\t' read -r visibility owner_type owner current_homepage <<<"${repo_info}"
plan=""

if [ "${owner_type}" = "Organization" ]; then
	plan="$(gh api "orgs/${owner}" --jq '.plan.name // empty' 2> /dev/null || true)"
elif [ "$(gh api user --jq .login 2> /dev/null || true)" = "${owner}" ]; then
	plan="$(gh api user --jq '.plan.name // empty' 2> /dev/null || true)"
fi

plan="${plan:-unknown}"

if [ -n "${new_visibility}" ] && [ "${new_visibility}" != "${visibility}" ]; then
	if [ "${new_visibility}" = "public" ]; then
		consequence="Anyone will be able to read the repository, its whole history included."
	else
		consequence="The repository will lose its stars and watchers, and forks stay public."
		[ "${plan}" = "free" ] && consequence+=" On the Free plan, its rulesets stop being enforced and its Pages site is unpublished."
	fi

	echo "Visibility: ${visibility} -> ${new_visibility}. ${consequence}"

	if [ "${yes}" = "false" ] && [ "${dry_run}" = "false" ]; then
		answer=""
		read -r -p "Make ${repo} ${new_visibility}? [y/N] " answer || true

		if [ "${answer}" != "y" ] && [ "${answer}" != "Y" ]; then
			echo "Not changed; nothing applied" >&2
			exit 1
		fi
	fi

	run gh repo edit "${repo}" --visibility "${new_visibility}" --accept-visibility-change-consequences
	visibility="${new_visibility}"
elif [ -n "${new_visibility}" ]; then
	echo "Already ${visibility}"
fi

case "${visibility}" in
	private | internal) private=true ;;
	*) private=false ;;
esac

paid=true
[ "${plan}" = "free" ] && paid=false

echo "Visibility: ${visibility} · owner plan: ${plan}"

if [ "${plan}" = "unknown" ]; then
	echo "Warning: couldn't read the owner's plan, so assuming a paid one; calls it doesn't cover will fail" >&2
fi

# Rulesets need a paid plan on a private repository.
rulesets_allowed=true

if [ "${private}" = "true" ] && [ "${paid}" = "false" ]; then
	rulesets_allowed=false
fi

# The App’s ID, for the rulesets’ bypass lists.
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
elif [ "${no_app}" = "false" ] && [ "${rulesets_allowed}" = "true" ] \
	&& { [ "${branch_ruleset}" = "true" ] || [ "${tag_ruleset}" = "true" ]; }; then
	echo "Warning: no --app-slug or --app-id, so the release App can't bypass the rulesets" >&2
fi

if [ "${admin_bypass}" != "none" ]; then
	# 5 is the repository admin role.
	bypass_actors="$(jq --arg mode "${admin_bypass}" \
		'. + [{actor_id: 5, actor_type: "RepositoryRole", bypass_mode: $mode}]' \
		<<<"${bypass_actors}")"
fi

# “Merge Hygiene” has the same list, but for the App with --app-tags-only.
branch_bypass_actors="${bypass_actors}"

if [ "${app_tags_only}" = "true" ]; then
	branch_bypass_actors="$(jq 'map(select(.actor_type != "Integration"))' \
		<<<"${bypass_actors}")"
fi

# The ID of the repository’s own ruleset with this name, if any.
ruleset_id() {
	gh api "repos/${repo}/rulesets?includes_parents=false" \
		--jq ".[] | select(.name == \"$1\") | .id" | head -1
}

# Creates the named ruleset, or replaces it if it exists, under that name or
# under the earlier name given as the third argument.
apply_ruleset() {
	local name="$1" body="$2" old_name="${3:-}" id

	id="$(ruleset_id "${name}")"

	if [ -z "${id}" ] && [ -n "${old_name}" ]; then
		id="$(ruleset_id "${old_name}")"
	fi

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
		--color "b60205" --description "Release a new major version when this merges"
	run gh label create "version:minor" --repo "${repo}" --force \
		--color "fbca04" --description "Release a new minor version when this merges"
	run gh label create "version:patch" --repo "${repo}" --force \
		--color "0e8a16" --description "Release a new patch version when this merges"
	run gh label create "version:none" --repo "${repo}" --force \
		--color "c5def5" --description "Leave the version alone when this merges"
fi

if [ "${rulesets_allowed}" = "false" ] \
	&& { [ "${branch_ruleset}" = "true" ] || [ "${tag_ruleset}" = "true" ]; }; then
	echo "Rulesets: skipped; a private repository needs GitHub Pro, Team or Enterprise for them (existing ones are kept, but not enforced)"
	branch_ruleset=false
	tag_ruleset=false
fi

if [ "${branch_ruleset}" = "true" ]; then
	# 15368 is GitHub Actions.
	checks_json="$(printf '%s\n' "${checks[@]}" | jq -R . \
		| jq -s '[.[] | {context: ., integration_id: 15368}]')"
	body="$(jq -n \
		--argjson bypass "${branch_bypass_actors}" \
		--argjson checks "${checks_json}" \
		--argjson signatures "${signatures}" \
		--argjson pull_request "${pull_request}" \
		--argjson approvals "${approvals}" \
		'{
			name: "Merge Hygiene",
			target: "branch",
			enforcement: "active",
			conditions: {ref_name: {include: ["~DEFAULT_BRANCH"], exclude: []}},
			bypass_actors: $bypass,
			rules: (
				(if $signatures then [{type: "required_signatures"}] else [] end)
				+ [{type: "required_status_checks", parameters: {
					strict_required_status_checks_policy: false,
					do_not_enforce_on_create: true,
					required_status_checks: $checks
				}}]
				+ (if $pull_request then [{type: "pull_request", parameters: {
					required_approving_review_count: $approvals,
					dismiss_stale_reviews_on_push: false,
					required_reviewers: [],
					require_code_owner_review: false,
					require_last_push_approval: false,
					required_review_thread_resolution: false,
					require_extra_approval_for_unattributed_changes: true,
					allowed_merge_methods: ["merge", "squash", "rebase"]
				}}] else [] end)
			)
		}')"
	apply_ruleset "Merge Hygiene" "${body}"

	body="$(jq -n '{
		name: "No force pushes or deletions",
		target: "branch",
		enforcement: "active",
		conditions: {ref_name: {include: ["~DEFAULT_BRANCH"], exclude: []}},
		bypass_actors: [],
		rules: [{type: "deletion"}, {type: "non_fast_forward"}]
	}')"
	apply_ruleset "No force pushes or deletions" "${body}"

	# The single ruleset earlier versions made; the two above replace it.
	old_id="$(ruleset_id "default branch")"

	if [ -n "${old_id}" ]; then
		echo "Deleting the old ruleset 'default branch' (${old_id})"
		run gh api --silent -X DELETE "repos/${repo}/rulesets/${old_id}"
	fi
fi

if [ "${tag_ruleset}" = "true" ]; then
	body="$(jq -n \
		--argjson bypass "${bypass_actors}" \
		--arg pattern "${tag_pattern}" \
		--argjson creation "${tag_creation}" \
		'{
			name: "Release Tags",
			target: "tag",
			enforcement: "active",
			conditions: {ref_name: {include: [$pattern], exclude: []}},
			bypass_actors: $bypass,
			rules: ([{type: "deletion"}, {type: "non_fast_forward"}, {type: "update"}]
				+ (if $creation then [{type: "creation"}] else [] end))
		}')"
	apply_ruleset "Release Tags" "${body}" "release tags"
fi

# Pages, unless a private repository would publish its docs unasked; a site
# is public even when its repository isn’t.
pages_on=false

if [ "${pages}" = "true" ]; then
	if [ "${private}" = "true" ] && [ "${private_pages}" = "false" ]; then
		echo "Pages: skipped; the repository is private, and its site would be public (--private-pages publishes it anyway)"
	elif [ "${private}" = "true" ] && [ "${paid}" = "false" ]; then
		echo "Pages: skipped; a private repository needs GitHub Pro, Team or Enterprise for it"
	else
		pages_on=true
	fi
fi

if gh api "repos/${repo}/pages" > /dev/null 2>&1; then
	pages_exists=true
else
	pages_exists=false
fi

if [ "${pages_on}" = "true" ]; then
	if [ "${pages_exists}" = "true" ]; then
		echo "Pages: building from Actions"
		run gh api --silent -X PUT "repos/${repo}/pages" -f build_type=workflow
	else
		echo "Pages: enabling, building from Actions"
		run gh api --silent -X POST "repos/${repo}/pages" -f build_type=workflow
	fi
elif [ "${private}" = "true" ] && [ "${pages_exists}" = "true" ] && [ "${private_pages}" = "false" ]; then
	echo "Pages: unpublishing; the repository is private, and its site would stay public"
	run gh api --silent -X DELETE "repos/${repo}/pages"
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

# The repository’s own settings, in one `gh repo edit`.
edit_args=()

if [ "${description_set}" = "true" ]; then
	echo "Description: ${description}"
	edit_args+=(--description "${description}")
fi

pages_url="https://$(tr "[:upper:]" "[:lower:]" <<<"${owner}").github.io/${repo#*/}"

if [ "${homepage_set}" = "true" ]; then
	echo "Homepage: ${homepage}"
	edit_args+=(--homepage "${homepage}")
elif [ "${pages_homepage}" = "true" ] && [ "${pages_on}" = "true" ]; then
	echo "Homepage: ${pages_url}"
	edit_args+=(--homepage "${pages_url}")
elif [ "${pages_homepage}" = "true" ] && [ "${current_homepage%/}" = "${pages_url}" ]; then
	echo "Homepage: clearing ${pages_url}, which isn't published"
	edit_args+=(--homepage "")
fi

if [ "${delete_branch}" = "true" ]; then
	echo "Delete branches on merge"
	edit_args+=(--delete-branch-on-merge)
fi

if [ "${wiki}" = "false" ]; then
	echo "No wiki"
	edit_args+=(--enable-wiki=false)
fi

if [ "${projects}" = "false" ]; then
	echo "No Projects"
	edit_args+=(--enable-projects=false)
fi

if [ ${#edit_args[@]} -gt 0 ]; then
	run gh repo edit "${repo}" "${edit_args[@]}"
fi

if [ "${security}" = "true" ]; then
	echo "Security: Dependabot alerts and security updates"
	run gh api --silent -X PUT "repos/${repo}/vulnerability-alerts"
	run gh api --silent -X PUT "repos/${repo}/automated-security-fixes"
	body="$(jq -n '{security_and_analysis: {
		secret_scanning: {status: "enabled"},
		secret_scanning_push_protection: {status: "enabled"}
	}}')"

	if [ "${private}" = "false" ]; then
		echo "Security: secret scanning with push protection"
		run_api_body "${body}" -X PATCH "repos/${repo}"
	elif [ "${owner_type}" = "Organization" ] && [ "${paid}" = "true" ]; then
		echo "Security: secret scanning with push protection, if the organization has GitHub Secret Protection"
		run_api_body "${body}" -X PATCH "repos/${repo}" \
			|| echo "Warning: secret scanning needs GitHub Secret Protection on a private repository; skipped" >&2
	else
		echo "Security: no secret scanning; GitHub offers it for a private repository only in an organization with GitHub Secret Protection"
	fi
fi

if [ "${vulnerability_reporting}" = "true" ]; then
	if [ "${private}" = "true" ]; then
		echo "Private vulnerability reporting: skipped; GitHub offers it for public repositories only"
	else
		echo "Private vulnerability reporting"
		run gh api --silent -X PUT "repos/${repo}/private-vulnerability-reporting"
	fi
fi

if [ "${workflow_permissions}" = "true" ]; then
	echo "Actions: read-only GITHUB_TOKEN by default, can't approve pull requests"
	body="$(jq -n '{
		default_workflow_permissions: "read",
		can_approve_pull_request_reviews: false
	}')"
	run_api_body "${body}" -X PUT "repos/${repo}/actions/permissions/workflow"
fi

echo "Done"
