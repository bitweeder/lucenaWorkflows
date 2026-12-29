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
#   --app-tags-only          let the App bypass “Release Tags” but nothing on
#                            the default branch, for a repository where it only
#                            pushes tags (`tag-merge.yml` with `version-from:
#                            tags`)
#   --no-app                 the repository has no release App (it doesn’t
#                            bump versions or tag releases through one), so
#                            don’t warn that none was given
#   --check NAME             a status check the default branch requires,
#                            from GitHub Actions; repeatable; default
#                            `CI Result`
#   --no-checks              require no status check, for a repository without
#                            CI: nobody can merge past a check that never
#                            reports
#   --no-signatures          don’t require signed commits
#   --no-labels              skip the `version:*` labels
#   --no-branch-ruleset      skip the three default-branch rulesets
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
#   --secret NAME=VALUE      set a repository secret; `NAME=@FILE` reads it
#                            from a file; repeatable. A workflow on any branch
#                            can read it, so keep it for low-privilege tokens
#                            that CI needs everywhere
#   --env-secret NAME=VALUE  set a secret in the `release` environment, which
#                            only the default branch’s runs can read, and
#                            delete any repository secret with the same name;
#                            `NAME=@FILE` and repeating work as for --secret.
#                            Use it for whatever can change something, such as
#                            the release App’s credentials
#   --description TEXT       set the repository’s description
#   --homepage URL           set the repository’s website (e.g. its Pages URL)
#   --no-delete-branch-on-merge
#                            leave “automatically delete head branches” alone
#                            (by default it’s turned on); the old
#                            --delete-branch-on-merge is accepted and does
#                            nothing
#   --all-merge-methods      leave the pull request merge methods alone (by
#                            default only squash merges are allowed, with the
#                            pull request’s title as the message)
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
# The rulesets. All the rules that apply to a branch are enforced together, so
# each rule is in one ruleset only, and there’s one ruleset per bypass list:
#
#   ruleset                      rules                    App       admins
#   “Pull Requests Only”         update                   always¹   only to merge
#                                                                   a pull request
#   “Merge Hygiene”              required checks,         always¹   no
#                                signed commits
#   “No force pushes or          deletion,                no        no
#   deletions”                   non-fast-forward
#   “Release Tags”               creation, update,        always    always
#                                deletion
#
#   ¹ no with --app-tags-only
#
#   - “Pull Requests Only” on the default branch: nobody pushes to it, and only
#     an admin merges into it. An admin’s bypass works only for merging a pull
#     request, so GitHub asks to confirm it each time. There’s no `pull_request`
#     rule asking for an approval as well: `update` already stops everyone it
#     would, and an approval only proves that someone’s token gave it. The
#     release App bypasses it, since its bump and release commits are pushed
#     directly.
#   - “Merge Hygiene” on the default branch: signed commits, a pull request’s
#     own included even when it’s squashed; and the checks, from GitHub Actions
#     only (so no other integration can report them), required on a pull
#     request’s own head but not up to date with the branch, since every merge
#     is followed by a version bump commit that would otherwise make every
#     other pull request stale. It binds admins too. If a check can’t report
#     (say, GitHub Actions is down), disable this ruleset in the repository’s
#     settings for as long as it takes. The App bypasses it, since its commits
#     are unsigned and untested when it pushes them.
#   - “No force pushes or deletions” on the default branch, with no bypass
#     at all, so not even the App or an admin can rewrite or delete it.
#   - “Release Tags”: only the App and admins can move or delete release tags,
#     or, unless --no-tag-creation, create them. Blocking updates blocks force
#     pushes too.
# Each is updated in place when it exists. Earlier versions of this script
# made “default branch” and “release tags”: the first is deleted once the new
# ones exist, and the second is renamed.
#
# So whoever pushes branches for pull requests, an agent included, needs an
# account of its own without the admin role: an admin’s key can push release
# tags, and an admin’s token can merge.
#
# The `release` environment. `bump-version.yml`, `tag-merge.yml` and
# `tag-release.yml` run in it, and it accepts runs of the default branch only.
# The App’s credentials belong there: a workflow pushed to any branch can read
# a repository secret, and so could push to the default branch as the App. The
# script creates it when it’s given the App or an --env-secret.
#
# Since v2 it also sets, unless an option above says not to, the repository
# settings every Lucena project shares: head branches deleted once merged; no
# wiki or Projects; Dependabot alerts and security updates, and secret
# scanning with push protection; and a read-only `GITHUB_TOKEN` by default
# that can’t approve pull requests. v1 changed none of these unless asked.
# Since v3, squash merges only: GitHub can’t sign a rebase merge, and one commit
# per pull request keeps each merge, its version and its revert together.
#
# Public and private repositories. The script reads the repository’s
# visibility (`internal` counts as private) and its owner’s plan (`free`,
# `pro`, `team`, …; `unknown` when it can’t see it, as for someone else’s
# account or an organization it doesn’t administer) and applies only what
# GitHub offers there, saying what it skips:
#
#   setting                     public   private, Free   private, paid plan
#   rulesets                    yes      no              yes
#   `release` environment       yes      no; its secrets yes
#                                        go in the
#                                        repository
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
# either way. Going public adds the rulesets, the environment (pass its secrets
# again with --env-secret), Pages, secret scanning and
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
#     name (e.g. `--env-secret RELEASE_APP_CLIENT_ID=Iv23… --env-secret
#     RELEASE_APP_PRIVATE_KEY=@app.private-key.pem`), once the repository’s
#     callers on the default branch use v3: v2’s workflows can’t read them
#     there
#   - removing classic branch protection from the default branch: GitHub
#     enforces it along with the rulesets, whose bypass lists don’t apply to
#     it, so it can stop the App’s pushes. The script warns if there is any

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
require_checks=true
signatures=true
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
env_secrets=()
environment=release
description=""
description_set=false
homepage=""
homepage_set=false
delete_branch=true
squash_only=true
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
		--no-checks) require_checks=false; shift ;;
		--no-signatures) signatures=false; shift ;;
		--approvals | --no-pull-request | --admin-bypass)
			echo "$1 was removed in v3: nobody pushes to the default branch, and admins merge pull requests into it once the checks pass" >&2
			exit 2
			;;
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
		--env-secret) env_secrets+=("$2"); shift 2 ;;
		--description) description="$2"; description_set=true; shift 2 ;;
		--homepage) homepage="$2"; homepage_set=true; shift 2 ;;
		--delete-branch-on-merge) delete_branch=true; shift ;;
		--no-delete-branch-on-merge) delete_branch=false; shift ;;
		--all-merge-methods) squash_only=false; shift ;;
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

if [ "${require_checks}" = "false" ] && [ ${#checks[@]} -gt 0 ]; then
	echo "Give --check or --no-checks, not both" >&2
	exit 2
fi

case "${new_visibility}" in
	"" | public | private) ;;
	*) echo "--visibility must be public or private" >&2; exit 2 ;;
esac

if [ "${require_checks}" = "true" ] && [ ${#checks[@]} -eq 0 ]; then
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
	--jq '[.visibility, .owner.type, .owner.login, .default_branch, (.homepage // "")] | @tsv')"
IFS=$'\t' read -r visibility owner_type owner default_branch current_homepage <<<"${repo_info}"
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

# Rulesets and environments need a paid plan on a private repository.
rulesets_allowed=true
environments_allowed=true

if [ "${private}" = "true" ] && [ "${paid}" = "false" ]; then
	rulesets_allowed=false
	environments_allowed=false
fi

# The App, for the rulesets’ bypass lists.
app_actors='[]'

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
	app_actors="$(jq -n --argjson id "${app_id}" \
		'[{actor_id: $id, actor_type: "Integration", bypass_mode: "always"}]')"
elif [ "${no_app}" = "false" ] && [ "${rulesets_allowed}" = "true" ] \
	&& { [ "${branch_ruleset}" = "true" ] || [ "${tag_ruleset}" = "true" ]; }; then
	echo "Warning: no --app-slug or --app-id, so the release App can't bypass the rulesets" >&2
fi

# With --app-tags-only, the App bypasses nothing on the default branch.
branch_app_actors="${app_actors}"

if [ "${app_tags_only}" = "true" ]; then
	branch_app_actors='[]'
fi

# Adds repository admins (role 5) to a bypass list, with this bypass mode.
# GitHub allows `pull_request` only in a branch ruleset.
with_admins() {
	jq --arg mode "$2" \
		'. + [{actor_id: 5, actor_type: "RepositoryRole", bypass_mode: $mode}]' <<<"$1"
}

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

# Deletes the named ruleset, if it exists.
delete_ruleset() {
	local id

	id="$(ruleset_id "$1")"

	if [ -n "${id}" ]; then
		echo "Deleting ruleset '$1' (${id})"
		run gh api --silent -X DELETE "repos/${repo}/rulesets/${id}"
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
	# First, so an older “Merge Hygiene” isn’t replaced before this protects the
	# branch.
	body="$(jq -n --argjson bypass "$(with_admins "${branch_app_actors}" pull_request)" '{
		name: "Pull Requests Only",
		target: "branch",
		enforcement: "active",
		conditions: {ref_name: {include: ["~DEFAULT_BRANCH"], exclude: []}},
		bypass_actors: $bypass,
		rules: [{type: "update"}]
	}')"
	apply_ruleset "Pull Requests Only" "${body}"

	# 15368 is GitHub Actions.
	checks_json="$(printf '%s\n' "${checks[@]+"${checks[@]}"}" | jq -R 'select(. != "")' \
		| jq -s '[.[] | {context: ., integration_id: 15368}]')"
	body="$(jq -n \
		--argjson bypass "${branch_app_actors}" \
		--argjson checks "${checks_json}" \
		--argjson signatures "${signatures}" \
		'{
			name: "Merge Hygiene",
			target: "branch",
			enforcement: "active",
			conditions: {ref_name: {include: ["~DEFAULT_BRANCH"], exclude: []}},
			bypass_actors: $bypass,
			rules: (
				(if $signatures then [{type: "required_signatures"}] else [] end)
				+ (if $checks != [] then [{type: "required_status_checks", parameters: {
					strict_required_status_checks_policy: false,
					do_not_enforce_on_create: true,
					required_status_checks: $checks
				}}] else [] end)
			)
		}')"

	if [ "$(jq '.rules | length' <<<"${body}")" -gt 0 ]; then
		apply_ruleset "Merge Hygiene" "${body}"
	else
		delete_ruleset "Merge Hygiene"
	fi

	body="$(jq -n '{
		name: "No force pushes or deletions",
		target: "branch",
		enforcement: "active",
		conditions: {ref_name: {include: ["~DEFAULT_BRANCH"], exclude: []}},
		bypass_actors: [],
		rules: [{type: "deletion"}, {type: "non_fast_forward"}]
	}')"
	apply_ruleset "No force pushes or deletions" "${body}"

	# The single ruleset earlier versions made; the ones above replace it.
	delete_ruleset "default branch"
fi

if [ "${tag_ruleset}" = "true" ]; then
	body="$(jq -n \
		--argjson bypass "$(with_admins "${app_actors}" always)" \
		--arg pattern "${tag_pattern}" \
		--argjson creation "${tag_creation}" \
		'{
			name: "Release Tags",
			target: "tag",
			enforcement: "active",
			conditions: {ref_name: {include: [$pattern], exclude: []}},
			bypass_actors: $bypass,
			rules: ([{type: "deletion"}, {type: "update"}]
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

# Sets the secret in a NAME=VALUE or NAME=@FILE assignment; other arguments go
# to `gh secret set`. A dry run never prints a value.
set_secret() {
	local assignment="$1" name value
	shift
	name="${assignment%%=*}"
	value="${assignment#*=}"

	if [ "${value:0:1}" = "@" ]; then
		if [ "${dry_run}" = "true" ]; then
			echo "+ gh secret set ${name} --repo ${repo}${*:+ $*} < ${value:1}"
		else
			gh secret set "${name}" --repo "${repo}" "$@" < "${value:1}"
		fi
	elif [ "${dry_run}" = "true" ]; then
		echo "+ gh secret set ${name} --repo ${repo}${*:+ $*} --body <value>"
	else
		gh secret set "${name}" --repo "${repo}" "$@" --body "${value}"
	fi
}

for assignment in "${secrets[@]+"${secrets[@]}"}"; do
	echo "Secret ${assignment%%=*}"
	set_secret "${assignment}"
done

# The environment, which only the default branch’s runs may use.
if [ "${environments_allowed}" = "true" ] \
	&& { [ -n "${app_id}" ] || [ ${#env_secrets[@]} -gt 0 ]; }; then
	echo "Environment ${environment}: ${default_branch} only"
	environment_api="repos/${repo}/environments/${environment}"

	# Setting it up again would clear any reviewers added by hand.
	if [ "$(gh api "${environment_api}" \
		--jq '.deployment_branch_policy.custom_branch_policies' 2> /dev/null || true)" != "true" ]; then
		body='{"deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}'
		run_api_body "${body}" -X PUT "${environment_api}"
	fi

	# Each policy’s ID, type and name; none if the environment is new (`gh`
	# prints the error’s body, so its output counts only if it succeeds).
	if ! policies="$(gh api "${environment_api}/deployment-branch-policies" \
		--jq '.branch_policies[] | [.id, .type, .name] | @tsv' 2> /dev/null)"; then
		policies=""
	fi

	policy_found=false

	while IFS=$'\t' read -r policy_id policy_type policy_name; do
		if [ -z "${policy_id}" ]; then
			continue
		elif [ "${policy_type}" = "branch" ] && [ "${policy_name}" = "${default_branch}" ]; then
			policy_found=true
		else
			echo "Environment ${environment}: no longer for the ${policy_type} ${policy_name}"
			run gh api --silent -X DELETE "${environment_api}/deployment-branch-policies/${policy_id}"
		fi
	done <<<"${policies}"

	if [ "${policy_found}" = "false" ]; then
		run gh api --silent -X POST "${environment_api}/deployment-branch-policies" \
			-f "name=${default_branch}" -f type=branch
	fi
fi

# The repository secrets’ names, one per line.
repo_secrets="$(gh secret list --repo "${repo}" --json name --jq '.[].name' 2> /dev/null || true)"

for assignment in "${env_secrets[@]+"${env_secrets[@]}"}"; do
	name="${assignment%%=*}"

	if [ "${environments_allowed}" = "false" ]; then
		echo "Warning: a private repository needs GitHub Pro, Team or Enterprise for environments, so ${name} becomes a repository secret, which a workflow on any branch can read" >&2
		set_secret "${assignment}"
		continue
	fi

	echo "Secret ${name}, in the environment ${environment}"
	set_secret "${assignment}" --env "${environment}"

	# Any branch could still read this copy.
	if grep -Fxq -- "${name}" <<<"${repo_secrets}"; then
		echo "Deleting the repository secret ${name}"
		run gh secret delete "${name}" --repo "${repo}"
		repo_secrets="$(grep -Fxv -- "${name}" <<<"${repo_secrets}" || true)"
	fi
done

if [ "${environments_allowed}" = "true" ] && [ -n "${app_id}" ] \
	&& grep -Fxq RELEASE_APP_PRIVATE_KEY <<<"${repo_secrets}"; then
	echo "Warning: RELEASE_APP_PRIVATE_KEY is a repository secret, so a workflow on any branch can read it and push as the App. Once the callers use v3, move it with --env-secret" >&2
fi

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

if [ "${squash_only}" = "true" ]; then
	echo "Squash merges only"
	edit_args+=(--enable-squash-merge --enable-merge-commit=false --enable-rebase-merge=false)
	edit_args+=(--squash-merge-commit-message pr-title)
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

# Last, so it isn’t lost among the rest. A missing branch has none.
if [ "${branch_ruleset}" = "true" ] \
	&& [ "$(gh api "repos/${repo}/branches/${default_branch}" \
		--jq .protection.enabled 2> /dev/null || true)" = "true" ]; then
	echo "Warning: ${default_branch} also has classic branch protection, which the rulesets' bypasses don't cover, so it can block the release App's pushes. Delete it: https://github.com/${repo}/settings/branches" >&2
fi

echo "Done"
