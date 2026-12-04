#!/usr/bin/env bash
#
# Lucena Workflows
# “docs-only.sh”
# Copyright © 2026 Lucena
# All Rights Reserved
#
# This file is distributed under the University of Illinois Open Source
# License. See LICENSE.md for details.
#
# Usage: docs-only.sh <base> <head> [<patterns-file>]
#
# Decides whether the changes from <base> to <head> need the tests. Prints
# `code=true` when they do and `code=false` when every changed file matches a
# docs-only pattern, the form `$GITHUB_OUTPUT` takes; the changed files go to
# stderr. Run it in a clone that has both commits.
#
# The patterns come from <patterns-file> (default `.github/docs-only.txt`) as
# read at <head>, one per line; blank lines and lines starting with `#` are
# skipped. They're shell patterns matched against the whole path, as in a
# `case` statement, so `*` also matches `/`: `*.md` is every Markdown file,
# and `docs/*` everything under `docs/`. Without the file, the defaults below
# apply. Keep the list conservative: anything not listed counts as code.
#
# When in doubt it says `true`: an empty, all-zero (new branch) or unknown
# <base> can’t be diffed. An empty diff says `false`, since the content is the
# same as something already tested.

set -euo pipefail

if [ $# -lt 2 ] || [ $# -gt 3 ]; then
	echo "usage: $0 <base> <head> [<patterns-file>]" >&2
	exit 2
fi

base="$1"
head="$2"
patterns_file="${3:-.github/docs-only.txt}"

default_patterns=(
	'*.md'
	'.gitignore'
	'*/.gitignore'
	'.github/ISSUE_TEMPLATE/*'
	'.github/PULL_REQUEST_TEMPLATE*'
	'.github/pull_request_template*'
	'.github/CODEOWNERS'
	'.github/dependabot.yml'
)

if ! git cat-file -e "${head}^{commit}" 2> /dev/null; then
	echo "Unknown head commit “${head}”" >&2
	exit 1
fi

if [ -z "${base}" ] || [[ "${base}" =~ ^0+$ ]] \
	|| ! git cat-file -e "${base}^{commit}" 2> /dev/null; then
	echo "No usable base (“${base}”); running the tests" >&2
	echo "code=true"
	exit 0
fi

# The head’s own list, so a branch that changes it is classified by it.
patterns=()

if git cat-file -e "${head}:${patterns_file}" 2> /dev/null; then
	while IFS= read -r line || [ -n "${line}" ]; do
		line="${line%$'\r'}"
		line="${line#"${line%%[![:space:]]*}"}"
		line="${line%"${line##*[![:space:]]}"}"

		if [ -n "${line}" ] && [ "${line:0:1}" != "#" ]; then
			patterns+=("${line}")
		fi
	done < <(git show "${head}:${patterns_file}")

	echo "Docs-only patterns from ${patterns_file}: ${#patterns[@]}" >&2
else
	patterns=("${default_patterns[@]}")
	echo "No ${patterns_file}; using the default docs-only patterns" >&2
fi

docs_only() {
	local pattern

	for pattern in "${patterns[@]}"; do
		# Unquoted on purpose: the pattern is a glob.
		# shellcheck disable=SC2254
		case "$1" in
			${pattern}) return 0 ;;
		esac
	done

	return 1
}

# Through a file, so a failing `git diff` stops the script (`set -e` can’t see
# into a process substitution).
list="$(mktemp)"
trap 'rm -f "${list}"' EXIT
git diff -z --name-only --no-renames "${base}" "${head}" -- > "${list}"

code=false
changed=0

while IFS= read -r -d '' file; do
	changed=$((changed + 1))

	if docs_only "${file}"; then
		echo "  docs: ${file}" >&2
	else
		echo "  code: ${file}" >&2
		code=true
	fi
done < "${list}"

echo "${changed} changed file(s) from ${base} to ${head}; code=${code}" >&2
echo "code=${code}"
