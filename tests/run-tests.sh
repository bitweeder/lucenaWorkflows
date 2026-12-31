#!/usr/bin/env bash
#
# Lucena Workflows
# “tests/run-tests.sh”
# Copyright © 2026 Lucena
# All Rights Reserved
#
# This file is distributed under the University of Illinois Open Source
# License. See LICENSE.md for details.
#
# Usage: tests/run-tests.sh [--fixture]
#
# Tests the scripts behind the actions and CMake modules, in scratch git
# repositories with no network access:
#   - cmake/LucenaSetVersion.cmake: every mode and error, `.cmake` and plain
#     version files, generated files
#   - actions/docs-only/docs-only.sh: the patterns file, the defaults, and
#     the cases that always run the tests
#   - actions/version-commit/version-commit.sh: bumps, set versions, tags,
#     dry runs and refusals, against a local bare remote
#   - actions/merged-pr/merged-pr.sh and actions/tested-run/tested-run.sh,
#     against a stub `gh`
#   - actions/tested-branch/tested-branch.sh, in a repository with real merges
#     and bumps, against a stub `gh`
#   - bump-version.yml’s Choose Bump step for each event (`run-step.py`), and
#     that changes.yml defers exactly the merges it bumps
#   - tag-merge.yml’s steps, against a local bare remote, and
#     draft-release.yml’s, against a stub `gh`
#   - doxygen-pages.yml’s Check Pages step, against a stub `gh`
#   - lint.yml’s hadolint step, against a stub `hadolint`
#   - tools/check-pins.sh, against a stub `curl`
#   - tools/release.sh, against a local bare remote
#   - tools/settings/apply-settings.sh’s rulesets, environment, secrets and
#     repository settings, as dry runs
# With `--fixture`, it also configures, builds, tests and packs
# `tests/fixture` as a header-only and as a compiled library, checks the
# flags LucenaFlagDefaults and LucenaTargetDefaults give it, the formatting
# check and the files LucenaIdeSources lists, and runs
# `cmake-matrix.yml`’s own steps on it (`run-matrix-steps.py`; GoogleTest is
# fetched unless FETCHCONTENT_SOURCE_DIR_GOOGLETEST points at a copy).
# `.github/workflows/self-test.yml` runs it with `--fixture`.

set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

failures=0
passes=0

pass() { passes=$((passes + 1)); echo "ok: $*"; }
fail() { failures=$((failures + 1)); echo "FAILED: $*"; }

# expect <description> <expected exit status> <expected output regex> <command...>
expect() {
	local what="$1" status="$2" pattern="$3"
	shift 3
	local out rc=0
	out="$("$@" 2>&1)" || rc=$?

	if [ "${rc}" -ne "${status}" ]; then
		fail "${what}: exit ${rc}, expected ${status}"
		printf '    %s\n' "${out//$'\n'/$'\n'    }"
	elif [ -n "${pattern}" ] && ! grep -Eq -- "${pattern}" <<<"${out}"; then
		fail "${what}: output doesn’t match /${pattern}/"
		printf '    %s\n' "${out//$'\n'/$'\n'    }"
	else
		pass "${what}"
	fi
}

new_repo() {
	rm -rf "$1"
	mkdir -p "$1"
	git -C "$1" init -q -b main
	git -C "$1" config user.name test
	git -C "$1" config user.email test@example.com
	git -C "$1" config commit.gpgsign false
}

set_version() {
	cmake "$@" -P "${root}/cmake/LucenaSetVersion.cmake"
}

#	LucenaSetVersion.cmake

repo="${work}/version"
new_repo "${repo}"
cp -R "${root}/tests/fixture/cmake" "${root}/tests/fixture/include" "${repo}/"
cd "${repo}"
set_version -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_SHOW=ON > /dev/null
git add -A
git commit -qm initial

expect "show" 0 '^version=1\.0\.0$' set_version -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_SHOW=ON
expect "show lists files" 0 '^file=include/lwFixture/lwfVersion\.hpp$' set_version -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_SHOW=ON
expect "show changes nothing" 0 '^$' git status --porcelain
expect "bump patch" 0 '^version=1\.0\.1$' set_version -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_BUMP=patch
expect "header follows" 0 '"1\.0\.1"' cat include/lwFixture/lwfVersion.hpp
expect "bump minor" 0 '^version=1\.1\.0$' set_version -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_BUMP=minor
expect "bump major" 0 '^version=2\.0\.0$' set_version -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_BUMP=major
expect "set with tweak" 0 '^version=2\.0\.0\.7$' set_version -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_SET_VERSION=2.0.0.7
expect "bump clears tweak" 0 '^version=2\.0\.1$' set_version -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_BUMP=patch
expect "leading zeros dropped" 0 '^version=3\.4\.5$' set_version -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_SET_VERSION=03.04.05
expect "same version again" 0 '^version=3\.4\.5$' set_version -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_SET_VERSION=3.4.5
expect "lower refused" 1 'lower than' set_version -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_SET_VERSION=3.4.4
expect "bad version refused" 1 'X\.Y\.Z' set_version -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_SET_VERSION=3.4
expect "bad bump refused" 1 'major, minor or patch' set_version -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_BUMP=huge
expect "two modes refused" 1 'exactly one' set_version -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_BUMP=patch -DLUCENA_SHOW=ON
expect "no mode refused" 1 'exactly one' set_version -DLUCENA_VERSION_FILE=cmake/Version.cmake
expect "missing file refused" 1 'no version file' set_version -DLUCENA_VERSION_FILE=cmake/Nope.cmake -DLUCENA_SHOW=ON
expect "source dir from elsewhere" 0 '^version=3\.4\.6$' bash -c "cd / && cmake -DLUCENA_SOURCE_DIR='${repo}' -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_BUMP=patch -P '${root}/cmake/LucenaSetVersion.cmake'"
expect "only version files changed" 0 '' bash -c "[ -z \"\$(git status --porcelain | grep -v -E ' (cmake/Version\.cmake|include/lwFixture/lwfVersion\.hpp)$')\" ]"

sed -i.bak 's/^set (PROJECT_VERSION_MINOR \(.*\))$/set (PROJECT_VERSION_MINOR \1)\nset (PROJECT_VERSION_MINOR 9)/' cmake/Version.cmake
expect "duplicate line refused" 1 'expected one' set_version -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_BUMP=patch
mv cmake/Version.cmake.bak cmake/Version.cmake

printf '0.9.1\n' > VERSION
expect "text show" 0 '^version=0\.9\.1$' set_version -DLUCENA_VERSION_FILE=VERSION -DLUCENA_SHOW=ON
expect "text bump" 0 '^version=0\.10\.0$' set_version -DLUCENA_VERSION_FILE=VERSION -DLUCENA_BUMP=minor
expect "text file rewritten" 0 '^0\.10\.0$' cat VERSION
printf 'one\n' > VERSION
expect "bad text refused" 1 'must hold one' set_version -DLUCENA_VERSION_FILE=VERSION -DLUCENA_SHOW=ON

#	docs-only.sh

docs_only() {
	bash "${root}/actions/docs-only/docs-only.sh" "$@"
}

repo="${work}/docs"
new_repo "${repo}"
cd "${repo}"
mkdir -p src docs
echo a > README.md
echo a > src/a.cpp
git add -A
git commit -qm base
base="$(git rev-parse HEAD)"

echo b > README.md
git commit -qam "docs"
expect "docs-only by default" 0 '^code=false$' docs_only "${base}" HEAD

echo b > src/a.cpp
git commit -qam "code"
expect "code" 0 '^code=true$' docs_only "${base}" HEAD
expect "empty diff" 0 '^code=false$' docs_only HEAD HEAD
expect "zero base" 0 '^code=true$' docs_only 0000000000000000000000000000000000000000 HEAD
expect "empty base" 0 '^code=true$' docs_only "" HEAD
expect "unknown base" 0 '^code=true$' docs_only deadbeef HEAD
expect "unknown head" 1 'Unknown head' docs_only "${base}" deadbeef

mkdir -p .github
printf '# comment\n\ndocs/*\n  src/*.cpp  \n' > .github/docs-only.txt
git add -A
git commit -qm patterns
pbase="$(git rev-parse HEAD)"
echo c > src/a.cpp
echo c > "docs/with space.txt"
git add -A
git commit -qm "listed"
expect "patterns file" 0 '^code=false$' docs_only "${pbase}" HEAD
echo c > README.md
git commit -qam "readme"
expect "patterns file replaces defaults" 0 '^code=true$' docs_only "${pbase}" HEAD
expect "other patterns file" 0 '^code=true$' docs_only "${pbase}" HEAD .github/none.txt

#	version-commit.sh

remote="${work}/remote.git"
repo="${work}/commit"
new_repo "${repo}"
cp -R "${root}/tests/fixture/cmake" "${root}/tests/fixture/include" "${repo}/"
cd "${repo}"
set_version -DLUCENA_VERSION_FILE=cmake/Version.cmake -DLUCENA_SHOW=ON > /dev/null
git add -A
git commit -qm initial
git clone -q --bare "${repo}" "${remote}"
git remote add origin "${remote}"
git fetch -q origin

version_commit() {
	env SET_VERSION="${root}/cmake/LucenaSetVersion.cmake" VERSION_FILE=cmake/Version.cmake \
		BRANCH=main GITHUB_REPOSITORY=bitweeder/lwFixture "$@" \
		bash "${root}/actions/version-commit/version-commit.sh"
}

expect "bump commit" 0 '^version=1\.0\.1$' version_commit BUMP=patch MESSAGE="Bump version to {version} (#1)"
expect "bump pushed" 0 'Bump version to 1\.0\.1 \(#1\)' git --git-dir="${remote}" log -1 --format=%s main
expect "bump touched only version files" 0 '^(cmake/Version\.cmake|include/lwFixture/lwfVersion\.hpp|)$' \
	git --git-dir="${remote}" show --format= --name-only main
expect "dry run" 0 'Dry run: would push .* and tag it v2\.0\.0' version_commit VERSION=2.0.0 MESSAGE="Set version to {version}" TAG=true DRY_RUN=true
expect "dry run pushed nothing" 0 'Bump version to 1\.0\.1' git --git-dir="${remote}" log -1 --format=%s main
expect "release" 0 'Tagged v2\.0\.0' version_commit VERSION=2.0.0 MESSAGE="Set version to {version}" TAG=true
expect "tag pushed" 0 '^v2\.0\.0$' git --git-dir="${remote}" tag
expect "tag on the commit" 0 "$(git --git-dir="${remote}" rev-parse main)" git --git-dir="${remote}" rev-parse 'v2.0.0^{commit}'
expect "existing tag refused" 1 'already exists' version_commit MESSAGE="Set version to {version}" TAG=true
expect "release of current version" 0 'nothing to commit' version_commit VERSION=2.0.0 MESSAGE="x" TAG=false
expect "bump and version refused" 1 'not both' version_commit BUMP=patch VERSION=3.0.0 MESSAGE="x"
expect "bad version refused" 1 'X\.Y\.Z' version_commit VERSION=3 MESSAGE="x"
expect "after-ci: dry run" 0 'to be tagged v2\.0\.1 once its tests pass' version_commit BUMP=patch MESSAGE="Bump version to {version}" TAG=after-ci DRY_RUN=true
expect "after-ci: committed" 0 '^version=2\.0\.1$' version_commit BUMP=patch MESSAGE="Bump version to {version}" TAG=after-ci
expect "after-ci: marked" 0 '^Release-Version: 2\.0\.1$' git --git-dir="${remote}" log -1 --format=%b main
expect "after-ci: not tagged" 1 '' git --git-dir="${remote}" rev-parse -q --verify refs/tags/v2.0.1
expect "after-ci: current version tagged at once" 0 'Tagged v2\.0\.1' version_commit VERSION=2.0.1 MESSAGE=x TAG=after-ci
expect "bad tag mode refused" 1 'TAG must be' version_commit BUMP=patch MESSAGE=x TAG=maybe
echo stray > stray.txt
expect "untracked files refused" 1 'Unexpected changes' version_commit BUMP=patch MESSAGE=x
rm stray.txt

#	merged-pr.sh, against a stub `gh` that answers with STUB_PULLS (or fails
#	with STUB_FAIL) and logs each call

stub="${work}/stub"
mkdir -p "${stub}"
cat > "${stub}/gh" <<'STUB'
#!/usr/bin/env bash
echo "gh ${1:-} ${2:-}" >> "${STUB_LOG}"
[ -z "${STUB_FAIL:-}" ] || exit 1
while [ $# -gt 0 ] && [ "$1" != "--jq" ]; do shift; done
jq -c "$2" <<<"${STUB_PULLS}"
STUB
chmod +x "${stub}/gh"

merge_sha="1111111111111111111111111111111111111111"
other_sha="2222222222222222222222222222222222222222"
pulls='[{"number": 7, "merge_commit_sha": "'"${merge_sha}"'", "base": {"sha": "'"${other_sha}"'"}, "head": {"sha": "3333"},
	"labels": [{"name": "version:minor"}, {"name": "docs"}]}]'

merged_pr() {
	rm -f "${work}/stub.log"
	env PATH="${stub}:${PATH}" STUB_LOG="${work}/stub.log" GH_REPO=bitweeder/example \
		ATTEMPTS=3 DELAY=0 "$@" bash "${root}/actions/merged-pr/merged-pr.sh"
}

calls() { [ -f "${work}/stub.log" ] && wc -l < "${work}/stub.log" || echo 0; }

expect "merged-pr: match" 0 '^labels=\["version:minor","docs"\]$' merged_pr SHA="${merge_sha}" ACTOR=someone STUB_PULLS="${pulls}"
expect "merged-pr: match gives number and base" 0 "^base=${other_sha}\$" merged_pr SHA="${merge_sha}" ACTOR=someone STUB_PULLS="${pulls}"
expect "merged-pr: match gives the head" 0 '^head=3333$' merged_pr SHA="${merge_sha}" ACTOR=someone STUB_PULLS="${pulls}"
expect "merged-pr: another merge commit" 0 '^found=false$' merged_pr SHA="${other_sha}" ACTOR=someone STUB_PULLS="${pulls}"
expect "merged-pr: retried" 0 '^3$' calls
expect "merged-pr: no pull requests" 0 '^found=false$' merged_pr SHA="${merge_sha}" ACTOR=someone STUB_PULLS='[]'
expect "merged-pr: API failure" 0 '^found=false$' merged_pr SHA="${merge_sha}" ACTOR=someone STUB_FAIL=1 STUB_PULLS='[]'
expect "merged-pr: bot push" 0 '^found=false$' merged_pr SHA="${merge_sha}" 'ACTOR=lucena-release[bot]' STUB_PULLS="${pulls}"
expect "merged-pr: bot push asks nothing" 0 '^0$' calls
sha256="${merge_sha}${merge_sha:0:24}"
expect "merged-pr: SHA-256 repository" 0 '^number=7$' merged_pr SHA="${sha256}" ACTOR=someone \
	STUB_PULLS="[{\"number\": 7, \"merge_commit_sha\": \"${sha256}\", \"base\": {\"sha\": \"${sha256}\"}, \"labels\": []}]"
expect "merged-pr: neither length refused" 1 'full commit SHA' merged_pr SHA="${merge_sha}0" ACTOR=someone STUB_PULLS="${pulls}"
expect "merged-pr: short SHA refused" 1 'full commit SHA' merged_pr SHA=1111 ACTOR=someone STUB_PULLS="${pulls}"

#	bump-version.yml’s Choose Bump step for each kind of event, and changes.yml’s
#	deferral

if python3 -c 'import yaml' 2> /dev/null; then
	# GitHub sets every variable in a step’s `env:`, empty if need be.
	choose() {
		env -i PATH="${PATH}" HOME="${HOME}" EVENT= REQUESTED= PR_FOUND= PR_NUMBER= \
			DEFAULT_BUMP=patch TAG_LABELED=false TAG_BUMPS=false PR_LABELS= BEFORE= SHA= PRT_MERGED= PRT_NUMBER= PRT_LABELS= PRT_BASE= PRT_HEAD= "$@" \
			python3 "${root}/tests/run-step.py" "${root}/.github/workflows/bump-version.yml" bump "Choose Bump"
	}

	expect "choose: merge push" 0 'output: suffix= \(#7\)' choose EVENT=push PR_FOUND=true PR_NUMBER=7 'PR_LABELS=[]' BEFORE=aaa SHA=bbb
	expect "choose: merge push bumps patch" 0 'output: level=patch' choose EVENT=push PR_FOUND=true PR_NUMBER=7 'PR_LABELS=[]' BEFORE=aaa SHA=bbb
	expect "choose: merge push classifies the push" 0 'output: base=aaa' choose EVENT=push PR_FOUND=true PR_NUMBER=7 'PR_LABELS=[]' BEFORE=aaa SHA=bbb
	expect "choose: minor label" 0 'output: level=minor' choose EVENT=push PR_FOUND=true PR_NUMBER=7 'PR_LABELS=["version:minor"]' BEFORE=aaa SHA=bbb
	expect "choose: major label" 0 'output: level=major' choose EVENT=push PR_FOUND=true PR_NUMBER=7 'PR_LABELS=["x","version:major"]' BEFORE=aaa SHA=bbb
	expect "choose: none label" 0 'output: bump=false' choose EVENT=push PR_FOUND=true PR_NUMBER=7 'PR_LABELS=["version:none","version:major"]' BEFORE=aaa SHA=bbb
	expect "choose: direct push" 0 'output: bump=false' choose EVENT=push PR_FOUND=false
	expect "choose: push without lookup" 0 'output: bump=false' choose EVENT=push
	expect "choose: pull_request_target merged" 0 'output: head=mmm' choose EVENT=pull_request_target PRT_MERGED=true PRT_NUMBER=9 'PRT_LABELS=["version:minor"]' PRT_BASE=bbb PRT_HEAD=mmm
	expect "choose: pull_request_target closed" 0 'output: bump=false' choose EVENT=pull_request_target PRT_MERGED=false
	expect "choose: manual" 0 'output: classify=false' choose EVENT=workflow_dispatch REQUESTED=minor
	expect "choose: manual has no suffix" 0 'output: suffix=$' choose EVENT=workflow_dispatch REQUESTED=patch
	expect "choose: manual needs a part" 1 'needs bump' choose EVENT=workflow_dispatch REQUESTED=

	defer() {
		env -i PATH="${PATH}" HOME="${HOME}" DEFAULT_BUMP=patch TAG_LABELED=false TESTED_RUN= BRANCH_RUN= CLASSIFIED= CODE= FOUND= NUMBER= LABELS= \
			EVENT=push PRIVATE=false SKIP_PRIVATE_TESTS=false "$@" \
			python3 "${root}/tests/run-step.py" "${root}/.github/workflows/changes.yml" classify "Check for a Version Bump"
	}

	expect "defer: merge to be bumped" 0 'output: deferred=true' defer CLASSIFIED=true CODE=true FOUND=true NUMBER=7 'LABELS=["version:minor"]'
	expect "defer: version:none runs the tests" 0 'output: code=true' defer CLASSIFIED=true CODE=true FOUND=true NUMBER=7 'LABELS=["version:none"]'
	expect "defer: not a merge runs the tests" 0 'output: deferred=false' defer CLASSIFIED=true CODE=true FOUND=false
	expect "defer: docs-only skips" 0 'output: code=false' defer CLASSIFIED=true CODE=false
	expect "defer: tag or manual run runs the tests" 0 'output: code=true' defer CLASSIFIED=false
	expect "defer: tested tag skips the tests" 0 'output: code=false' defer CLASSIFIED=false TESTED_RUN=42

	merged=(CLASSIFIED=true CODE=true FOUND=true NUMBER=7)
	expect "defer: tested branch, no label" 0 'output: code=false' defer "${merged[@]}" 'LABELS=[]' DEFAULT_BUMP=none BRANCH_RUN=9
	expect "defer: tested branch isn’t a deferral" 0 'output: deferred=false' defer "${merged[@]}" 'LABELS=[]' DEFAULT_BUMP=none BRANCH_RUN=9
	expect "defer: tested branch, version:none" 0 'output: code=false' defer "${merged[@]}" 'LABELS=["version:none"]' BRANCH_RUN=9
	expect "defer: tested branch, bump commit" 0 'output: code=false' defer CLASSIFIED=true CODE=true FOUND=false BRANCH_RUN=9
	expect "defer: tested branch, but a bump follows" 0 'output: deferred=true' defer "${merged[@]}" 'LABELS=[]' BRANCH_RUN=9
	expect "defer: untested branch" 0 'output: code=true' defer "${merged[@]}" 'LABELS=[]' DEFAULT_BUMP=none

	# `tests` is `code`, except in a private repository that skips them.
	code_run=(CLASSIFIED=true CODE=true FOUND=false)
	for private in true false ''; do
		for skip in true false; do
			for event in push workflow_dispatch; do
				tests=true
				if [ "${private}${skip}${event}" = "truetruepush" ]; then tests=false; fi
				expect "tests: private=${private} skip=${skip} ${event}" 0 "output: tests=${tests}\$" \
					defer "${code_run[@]}" PRIVATE="${private}" SKIP_PRIVATE_TESTS="${skip}" EVENT="${event}"
			done
		done
	done
	private=(PRIVATE=true SKIP_PRIVATE_TESTS=true)
	expect "tests: a private repository still lints" 0 'output: code=true' defer "${code_run[@]}" "${private[@]}"
	expect "tests: private tag" 0 'output: tests=false' defer CLASSIFIED=false "${private[@]}"
	expect "tests: private tag by hand" 0 'output: tests=true' defer CLASSIFIED=false "${private[@]}" EVENT=workflow_dispatch
	expect "tests: docs-only" 0 'output: tests=false' defer CLASSIFIED=true CODE=false
	expect "tests: deferred" 0 'output: tests=false' defer "${merged[@]}" 'LABELS=[]'
	expect "tests: private merge is still deferred" 0 'output: deferred=true' defer "${merged[@]}" 'LABELS=[]' "${private[@]}"
	expect "tests: tested tag" 0 'output: tests=false' defer CLASSIFIED=false TESTED_RUN=42

	merge=(EVENT=push PR_FOUND=true PR_NUMBER=7 BEFORE=aaa SHA=bbb)
	expect "choose: patch label" 0 'output: level=patch' choose "${merge[@]}" 'PR_LABELS=["version:patch"]' DEFAULT_BUMP=none
	expect "choose: the largest label wins" 0 'output: level=minor' choose "${merge[@]}" 'PR_LABELS=["version:patch","version:minor"]'
	expect "choose: default none" 0 'no version label; no version bump' choose "${merge[@]}" 'PR_LABELS=["docs"]' DEFAULT_BUMP=none
	expect "choose: default minor" 0 'output: level=minor' choose "${merge[@]}" 'PR_LABELS=[]' DEFAULT_BUMP=minor
	expect "choose: bad default" 1 'default-bump must be' choose "${merge[@]}" 'PR_LABELS=[]' DEFAULT_BUMP=some
	expect "choose: a label doesn’t tag by default" 0 'output: tag=false' choose "${merge[@]}" 'PR_LABELS=["version:minor"]'
	expect "choose: a label still classifies by default" 0 'output: classify=true' choose "${merge[@]}" 'PR_LABELS=["version:minor"]'
	expect "choose: a label tags with tag-labeled" 0 'output: tag=after-ci' choose "${merge[@]}" 'PR_LABELS=["version:minor"]' TAG_LABELED=true
	expect "choose: a release isn’t classified" 0 'output: classify=false' choose "${merge[@]}" 'PR_LABELS=["version:minor"]' TAG_LABELED=true
	expect "choose: unlabeled doesn’t tag with tag-labeled" 0 'output: tag=false' choose "${merge[@]}" 'PR_LABELS=[]' TAG_LABELED=true
	expect "choose: a manual bump doesn’t tag with tag-labeled" 0 'output: tag=false' choose EVENT=workflow_dispatch REQUESTED=minor TAG_LABELED=true

	expect "choose: unlabeled tags with tag-bumps" 0 'output: tag=after-ci' choose "${merge[@]}" 'PR_LABELS=[]' TAG_LABELED=true TAG_BUMPS=true
	expect "choose: unlabeled is still classified with tag-bumps" 0 'output: classify=true' choose "${merge[@]}" 'PR_LABELS=[]' TAG_LABELED=true TAG_BUMPS=true
	expect "choose: a label tags with tag-bumps alone" 0 'output: tag=after-ci' choose "${merge[@]}" 'PR_LABELS=["version:minor"]' TAG_BUMPS=true
	expect "choose: a label is still classified with tag-bumps alone" 0 'output: classify=true' choose "${merge[@]}" 'PR_LABELS=["version:minor"]' TAG_BUMPS=true
	expect "choose: a manual bump tags with tag-bumps" 0 'output: tag=after-ci' choose EVENT=workflow_dispatch REQUESTED=minor TAG_BUMPS=true

	# Without a bump there’s no release, whatever else is set.
	never_tags() {
		local plan
		plan="$(choose "$@" TAG_LABELED=true TAG_BUMPS=true)"
		echo "${plan}"
		grep -q '^output: bump=false' <<<"${plan}" && ! grep -q '^output: tag=' <<<"${plan}"
	}
	expect "choose: version:none never tags" 0 '' never_tags "${merge[@]}" 'PR_LABELS=["version:none"]'
	expect "choose: version:none beats another label" 0 '' never_tags "${merge[@]}" 'PR_LABELS=["version:major","version:none"]'
	expect "choose: default none never tags" 0 '' never_tags "${merge[@]}" 'PR_LABELS=[]' DEFAULT_BUMP=none
	expect "choose: a direct push never tags" 0 '' never_tags EVENT=push PR_FOUND=false

	# `changes.yml` has no `tag-bumps`, so it can’t change what’s bumped.
	for label_set in '[]' '["version:none"]' '["version:patch"]' '["version:none","version:patch"]'; do
		plan_of() { choose "${merge[@]}" "PR_LABELS=${label_set}" TAG_LABELED=true "$1" | sed -E '/^(output: )?tag=/d'; }
		expect "choose: tag-bumps only changes the tag: ${label_set}" 0 '' diff <(plan_of TAG_BUMPS=false) <(plan_of TAG_BUMPS=true)
	done

	# A merge is deferred exactly when it’s bumped, or its tests never run.
	for default in patch minor major none; do
		for label_set in '[]' '["docs"]' '["version:none"]' '["version:patch"]' '["version:minor"]' \
			'["version:major"]' '["version:none","version:patch"]'; do
			bumped="$(choose "${merge[@]}" "PR_LABELS=${label_set}" DEFAULT_BUMP="${default}" | sed -n 's/^output: bump=//p')"
			expect "defer agrees with bump: ${default} ${label_set}" 0 "output: deferred=${bumped}\$" \
				defer CLASSIFIED=true CODE=true FOUND=true NUMBER=7 "LABELS=${label_set}" DEFAULT_BUMP="${default}"
		done
	done

	# The same for a docs-only merge with `tag-labeled`: `bump-version.yml`
	# drops one it classifies, so only an unclassified bump goes through.
	for default in patch none; do
		for label_set in '[]' '["version:none"]' '["version:patch"]' '["version:none","version:patch"]'; do
			plan="$(choose "${merge[@]}" "PR_LABELS=${label_set}" DEFAULT_BUMP="${default}" TAG_LABELED=true)"
			bumped=false
			if grep -q '^output: classify=false' <<<"${plan}"; then bumped=true; fi
			docs=(CLASSIFIED=true CODE=false FOUND=true NUMBER=7 "LABELS=${label_set}" DEFAULT_BUMP="${default}")
			expect "defer agrees with bump, docs-only: ${default} ${label_set}" 0 "output: deferred=${bumped}\$" \
				defer "${docs[@]}" TAG_LABELED=true
			expect "defer: docs-only never tested: ${default} ${label_set}" 0 'output: code=false' defer "${docs[@]}" TAG_LABELED=true
			expect "defer: docs-only without tag-labeled: ${default} ${label_set}" 0 'output: deferred=false' defer "${docs[@]}"
		done
	done
else
	echo "skipped: Choose Bump (needs Python with PyYAML)"
fi

#	tested-run.sh, against a stub `gh` serving STUB_RUNS, STUB_JOBS and
#	STUB_ARTIFACTS (whole API answers), which applies `--jq` as `gh` does

tested_stub="${work}/tested-stub"
mkdir -p "${tested_stub}"
cat > "${tested_stub}/gh" <<'STUB'
#!/usr/bin/env bash
filter=.
url=
while [ $# -gt 0 ]; do
	case "$1" in
		--jq) filter="$2"; shift ;;
		repos/*) url="$1" ;;
	esac
	shift
done
[ -z "${STUB_FAIL:-}" ] || exit 1
case "${url}" in
	*/jobs\?*) body="${STUB_JOBS}" ;;
	*/artifacts\?*) body="${STUB_ARTIFACTS}" ;;
	*/runs\?head_sha=*"branch=main"*) body="${STUB_RUNS}" ;;
	*) echo "unexpected: ${url}" >&2; exit 1 ;;
esac
jq -r "${filter}" <<<"${body}"
STUB
chmod +x "${tested_stub}/gh"

repo="${work}/tested"
new_repo "${repo}"
cd "${repo}"
echo 1.2.3 > VERSION
git add VERSION
git commit -qm release
git update-ref refs/remotes/origin/main HEAD

run_ok='{"workflow_runs":[{"id":41,"path":".github/workflows/develop.yml","event":"push"},{"id":42,"path":".github/workflows/main.yml","event":"push"}]}'
jobs_ok='{"jobs":[{"name":"lint / Lint","conclusion":"success"},{"name":"CI Result","conclusion":"success"}]}'

tested() {
	env PATH="${tested_stub}:${PATH}" TAG=v1.2.3 MAIN=main GH_REPO=o/r VERSION_FILE=VERSION PACKAGES=true \
		WORKFLOW_REF=o/r/.github/workflows/main.yml@refs/tags/v1.2.3 \
		SET_VERSION="${root}/cmake/LucenaSetVersion.cmake" STUB_RUNS="${run_ok}" STUB_JOBS="${jobs_ok}" \
		STUB_ARTIFACTS='{"artifacts":[{"name":"package-linux","expired":false}]}' "$@" \
		bash "${root}/actions/tested-run/tested-run.sh"
}

expect "tested-run: found" 0 '^run-id=42$' tested
expect "tested-run: no run" 0 '^run-id=$' tested STUB_RUNS='{"workflow_runs":[]}'
expect "tested-run: another workflow’s run" 0 '^run-id=$' tested \
	STUB_RUNS='{"workflow_runs":[{"id":41,"path":".github/workflows/develop.yml","event":"push"}]}'
expect "tested-run: failed run" 0 '^run-id=$' tested \
	STUB_JOBS='{"jobs":[{"name":"lint / Lint","conclusion":"success"},{"name":"CI Result","conclusion":"failure"}]}'
expect "tested-run: deferred run" 0 '^run-id=$' tested \
	STUB_JOBS='{"jobs":[{"name":"lint","conclusion":"skipped"},{"name":"CI Result","conclusion":"success"}]}'
expect "tested-run: linted but not built" 0 '^run-id=$' tested PACKAGES=false \
	STUB_JOBS='{"jobs":[{"name":"lint / Lint","conclusion":"success"},{"name":"build","conclusion":"skipped"},{"name":"CI Result","conclusion":"success"}]}'
expect "tested-run: linted and built" 0 '^run-id=42$' tested \
	STUB_JOBS='{"jobs":[{"name":"lint / Lint","conclusion":"success"},{"name":"build / Ubuntu","conclusion":"success"},{"name":"CI Result","conclusion":"success"}]}'
expect "tested-run: expired packages" 0 '^run-id=$' tested STUB_ARTIFACTS='{"artifacts":[{"name":"package-linux","expired":true}]}'
expect "tested-run: no packages" 0 '^run-id=$' tested STUB_ARTIFACTS='{"artifacts":[{"name":"test-log","expired":false}]}'
expect "tested-run: packages not needed" 0 '^run-id=42$' tested STUB_ARTIFACTS='{"artifacts":[]}' PACKAGES=false
expect "tested-run: API failure" 0 '^run-id=$' tested STUB_FAIL=1
expect "tested-run: wrong version" 1 "doesn't match the source's version 1\.2\.3" tested TAG=v1.2.4
expect "tested-run: no version file" 0 '^run-id=42$' tested TAG=v1.2.4 VERSION_FILE=
git checkout -qb elsewhere
git commit -q --allow-empty -m elsewhere
expect "tested-run: not on main" 1 "isn't on main" tested

#	tested-branch.sh: a repository whose main branch has a merge and its bump,
#	and a stub `gh` that serves STUB_PULLS, STUB_TREE (the branch’s last
#	commit’s), STUB_RUNS and STUB_JOBS, or fails for a URL matching STUB_FAIL

branch_stub="${work}/branch-stub"
mkdir -p "${branch_stub}"
cat > "${branch_stub}/gh" <<'STUB'
#!/usr/bin/env bash
filter=.
url=
while [ $# -gt 0 ]; do
	case "$1" in
		--jq) filter="$2"; shift ;;
		repos/*) url="$1" ;;
	esac
	shift
done
if [ -n "${STUB_FAIL:-}" ] && [[ "${url}" == *${STUB_FAIL}* ]]; then exit 1; fi
case "${url}" in
	*/commits/*/pulls) body="${STUB_PULLS}" ;;
	*/git/commits/"${STUB_HEAD}") body="{\"tree\":{\"sha\":\"${STUB_TREE}\"}}" ;;
	*/jobs\?*) body="${STUB_JOBS}" ;;
	*/runs\?head_sha="${STUB_HEAD}"*) body="${STUB_RUNS}" ;;
	*) echo "unexpected: ${url}" >&2; exit 1 ;;
esac
jq -r "${filter}" <<<"${body}"
STUB
chmod +x "${branch_stub}/gh"

repo="${work}/branch"
new_repo "${repo}"
cd "${repo}"
echo 1.2.3 > VERSION
echo one > code.txt
git add .
git commit -qm start
git checkout -qb develop
echo two > code.txt
git commit -qam change
branch_head="$(git rev-parse HEAD)"
branch_tree="$(git rev-parse 'HEAD^{tree}')"
git checkout -q main
git merge -q --no-ff -m "Merge #7" develop
merge_commit="$(git rev-parse HEAD)"

branch_pulls="[{\"number\": 7, \"merge_commit_sha\": \"${merge_commit}\", \"base\": {\"sha\": \"b\"},
	\"head\": {\"sha\": \"${branch_head}\"}, \"labels\": []}]"
branch_runs='{"workflow_runs":[{"id":40,"path":".github/workflows/other.yml","event":"push"},{"id":41,"path":".github/workflows/develop.yml","event":"push"}]}'
app='ACTOR=lucena-release[bot]'

branch() {
	env PATH="${branch_stub}:${PATH}" GH_REPO=o/r ACTOR=someone ATTEMPTS=1 DELAY=0 \
		WORKFLOW=.github/workflows/develop.yml VERSION_FILE=VERSION \
		SET_VERSION="${root}/cmake/LucenaSetVersion.cmake" STUB_PULLS="${branch_pulls}" \
		STUB_HEAD="${branch_head}" STUB_TREE="${branch_tree}" STUB_RUNS="${branch_runs}" STUB_JOBS="${jobs_ok}" "$@" \
		bash "${root}/actions/tested-branch/tested-branch.sh"
}

expect "tested-branch: merge" 0 '^run-id=41$' branch
expect "tested-branch: direct push" 0 '^run-id=$' branch STUB_PULLS='[]'
expect "tested-branch: main had moved on" 0 'differs from its branch' branch STUB_TREE="${merge_sha}"
expect "tested-branch: no run, as for a fork" 0 'No passing run' branch STUB_RUNS='{"workflow_runs":[]}'
expect "tested-branch: another event’s run" 0 '^run-id=$' branch \
	STUB_RUNS='{"workflow_runs":[{"id":41,"path":".github/workflows/develop.yml","event":"pull_request"}]}'
expect "tested-branch: failed run" 0 '^run-id=$' branch \
	STUB_JOBS='{"jobs":[{"name":"lint / Lint","conclusion":"success"},{"name":"CI Result","conclusion":"failure"}]}'
expect "tested-branch: skipped run" 0 '^run-id=$' branch \
	STUB_JOBS='{"jobs":[{"name":"lint","conclusion":"skipped"},{"name":"CI Result","conclusion":"success"}]}'
for url in /pulls /git/commits/ head_sha /jobs; do
	expect "tested-branch: API failure (${url})" 0 '^run-id=$' branch STUB_FAIL="${url}"
done
expect "tested-branch: a bot’s merge isn’t a bump" 0 '^run-id=$' branch "${app}"

# bump <message> <file> <text>...: a new commit on the merge
bump() {
	git reset -q --hard "${merge_commit}"
	local message="$1"
	shift
	while [ $# -gt 0 ]; do echo "$2" > "$1"; shift 2; done
	git add .
	git commit -qm "${message}"
}

bump "Bump version to 1.2.4 (#7)" VERSION 1.2.4
expect "tested-branch: bump commit" 0 '^run-id=41$' branch "${app}"
expect "tested-branch: a person’s version change" 0 '^run-id=$' branch
expect "tested-branch: bump without a version file" 0 '^run-id=$' branch "${app}" VERSION_FILE=
expect "tested-branch: unreadable version file" 0 '^run-id=$' branch "${app}" VERSION_FILE=code.txt
git commit -q --allow-empty -m "Bump again"
expect "tested-branch: empty bot commit" 0 'changes nothing' branch "${app}"
echo 1.2.5 > VERSION
git commit -qam "Bump version to 1.2.5"
expect "tested-branch: bump on a bump" 0 'No pull request merged' branch "${app}"
bump "Bump version to 1.2.4 (#7)" VERSION 1.2.4 extra.txt x
expect "tested-branch: bump with another file" 0 'changes extra\.txt' branch "${app}"
bump "Bump version to 1.3.0 (#7)"$'\n\n'"Release-Version: 1.3.0" VERSION 1.3.0
expect "tested-branch: release commit" 0 'is a release' branch "${app}"

#	A `.cmake` version file, whose generated files may change too.
git reset -q --hard "${merge_commit}"
mkdir cmake
printf '%s\n' '#' 'set (PROJECT_VERSION_MAJOR 1)' 'set (PROJECT_VERSION_MINOR 2)' 'set (PROJECT_VERSION_PATCH 4)' \
	'set (PROJECT_VERSION_TWEAK 0)' 'set (LUCENA_GENERATED_FILES "v.in" "generated.hpp")' > cmake/Version.cmake
echo generated > generated.hpp
git add .
git commit -qm bump
expect "tested-branch: bump with a generated file" 0 '^run-id=41$' branch "${app}" VERSION_FILE=cmake/Version.cmake
echo template > v.in
git add .
git commit -q --amend -m bump
expect "tested-branch: bump that changes a template" 0 'changes v\.in' branch "${app}" VERSION_FILE=cmake/Version.cmake

#	tag-merge.yml and draft-release.yml

if python3 -c 'import yaml' 2> /dev/null; then
	choose_release() {
		env DEFAULT_BUMP=none MAJOR_TAG=false 'ACTOR=lucena-release[bot]' MESSAGE= PR_FOUND= PR_NUMBER=7 PR_LABELS= VERSION_FROM=commit "$@" \
			python3 "${root}/tests/run-step.py" "${root}/.github/workflows/tag-merge.yml" tag "Choose Release"
	}
	release_message=$'Bump version to 1.2.3 (#7)\n\nRelease-Version: 1.2.3'
	labeled=(VERSION_FROM=tags PR_FOUND=true)

	expect "release: the App’s line" 0 'output: version=1\.2\.3$' choose_release MESSAGE="${release_message}"
	expect "release: someone else’s line" 0 'output: tag=false' choose_release MESSAGE="${release_message}" ACTOR=someone
	expect "release: no line" 0 'output: tag=false' choose_release MESSAGE="Bump version to 1.2.3"
	expect "release: the line has to be alone" 0 'output: tag=false' choose_release MESSAGE="See Release-Version: 1.2.3"
	expect "release: patch label" 0 'output: level=patch' choose_release "${labeled[@]}" 'PR_LABELS=["version:patch"]'
	expect "release: no label" 0 'output: tag=false' choose_release "${labeled[@]}" 'PR_LABELS=["docs"]'
	expect "release: none label" 0 'output: tag=false' choose_release "${labeled[@]}" 'PR_LABELS=["version:none","version:minor"]'
	expect "release: not a merge" 0 'output: tag=false' choose_release VERSION_FROM=tags PR_FOUND=false
	expect "release: major" 0 'output: level=major' choose_release "${labeled[@]}" 'PR_LABELS=["version:major"]'
	expect "release: major refused with a major tag" 1 'set up by hand' choose_release "${labeled[@]}" 'PR_LABELS=["version:major"]' MAJOR_TAG=true
	expect "release: default patch" 0 'output: level=patch' choose_release "${labeled[@]}" 'PR_LABELS=["docs"]' DEFAULT_BUMP=patch
	expect "release: none label beats the default" 0 'output: tag=false' choose_release "${labeled[@]}" 'PR_LABELS=["version:none"]' DEFAULT_BUMP=patch
	expect "release: minor label beats the default" 0 'output: level=minor' choose_release "${labeled[@]}" 'PR_LABELS=["version:minor"]' DEFAULT_BUMP=patch
	expect "release: not a merge, default patch" 0 'output: tag=false' choose_release VERSION_FROM=tags PR_FOUND=false DEFAULT_BUMP=patch
	expect "release: default major refused with a major tag" 1 'set up by hand' choose_release "${labeled[@]}" 'PR_LABELS=[]' DEFAULT_BUMP=major MAJOR_TAG=true
	expect "release: bad default refused" 1 'default-bump must be' choose_release "${labeled[@]}" 'PR_LABELS=[]' DEFAULT_BUMP=huge

	remote="${work}/tag-remote.git"
	repo="${work}/tag"
	new_repo "${repo}"
	cd "${repo}"
	git commit -q --allow-empty -m one
	git tag -a v2.9.0 -m x
	git tag -a v2.10.0 -m x
	git tag -a v2 -m x
	git commit -q --allow-empty -m two
	git clone -q --bare "${repo}" "${remote}"
	git remote add origin "${remote}"

	tag_step() {
		env GITHUB_REPOSITORY=o/r VERSION= LEVEL= MAJOR_TAG=false "$@" \
			python3 "${root}/tests/run-step.py" "${root}/.github/workflows/tag-merge.yml" tag "Tag"
	}
	remote_commit() { git --git-dir="${remote}" rev-parse "$1^{commit}"; }

	expect "tag: patch" 0 'Tagged .* v2\.10\.1' tag_step LEVEL=patch MAJOR_TAG=true
	expect "tag: pushed" 0 "^$(git rev-parse HEAD)\$" remote_commit v2.10.1
	expect "tag: major tag moved" 0 "^$(git rev-parse HEAD)\$" remote_commit v2
	expect "tag: already released" 0 'already released in v2\.10\.1' tag_step LEVEL=minor MAJOR_TAG=true
	git commit -q --allow-empty -m three
	expect "tag: minor" 0 'Tagged .* v2\.11\.0' tag_step LEVEL=minor
	expect "tag: major tag left alone" 0 "^$(git rev-parse HEAD~1)\$" remote_commit v2
	git commit -q --allow-empty -m four
	expect "tag: major" 0 'Tagged .* v3\.0\.0' tag_step LEVEL=major
	git commit -q --allow-empty -m five
	expect "tag: given version" 0 'Tagged .* v3\.0\.1\.4' tag_step VERSION=3.0.1.4
	expect "tag: given version again" 0 'is already on' tag_step VERSION=3.0.1.4
	expect "tag: given version taken" 1 'already exists' tag_step VERSION=2.10.1

	# The remote rejects the first push, as when another run tags first.
	git commit -q --allow-empty -m six
	cat > "${remote}/hooks/pre-receive" <<'HOOK'
#!/usr/bin/env bash
[ ! -e raced ] || exit 0
touch raced
exit 1
HOOK
	chmod +x "${remote}/hooks/pre-receive"
	expect "tag: rejected push retried" 0 'Push rejected \(attempt 1\)' tag_step LEVEL=patch
	expect "tag: retried push landed" 0 "^$(git rev-parse HEAD)\$" remote_commit v3.0.1

	# GitHub’s refusal, for an App without the Workflows permission.
	git commit -q --allow-empty -m seven
	cat > "${remote}/hooks/pre-receive" <<'HOOK'
#!/usr/bin/env bash
echo x >> refusals
echo 'refusing to allow a GitHub App to create or update workflow `.github/workflows/a.yml` without `workflows` permission'
exit 1
HOOK
	expect "tag: refusal explained" 1 "git tag -a v3\.0\.2 -m 'r 3\.0\.2' $(git rev-parse HEAD)\$" tag_step LEVEL=patch
	expect "tag: refusal not retried" 0 '^1$' grep -c x "${remote}/refusals"
	git tag -d v3.0.2 > /dev/null
	expect "tag: refusal explains the major tag" 1 'git push --force origin refs/tags/v3$' tag_step LEVEL=patch MAJOR_TAG=true

	# The stub answers with STUB_VIEW (`true` for a draft, `false` for a
	# published release, empty for none), STUB_RELEASES and STUB_TAGS, and logs
	# what it’s asked to change.
	draft_stub="${work}/draft-stub"
	mkdir -p "${draft_stub}"
	cat > "${draft_stub}/gh" <<'STUB'
#!/usr/bin/env bash
case "$1 $2" in
	"release view") [ -n "${STUB_VIEW}" ] && echo "${STUB_VIEW}" ;;
	"release list") printf '%s\n' ${STUB_RELEASES} ;;
	"release "*) echo "gh $*" ;;
	"api "*) if [[ "$*" == *compare* ]]; then echo "${STUB_STATUS}"; else printf '%s\n' ${STUB_TAGS}; fi ;;
esac
STUB
	chmod +x "${draft_stub}/gh"
	mkdir -p "${work}/draft/package"
	cd "${work}/draft"
	touch package/a.zip

	draft_step() {
		local step="$1"
		shift
		env PATH="${draft_stub}:${PATH}" GITHUB_REF_NAME=v2.10.0 GH_REPO=o/r MAIN=main REQUIRE_PACKAGES=true \
			STUB_VIEW= STUB_RELEASES= STUB_TAGS= STUB_STATUS=behind "$@" \
			python3 "${root}/tests/run-step.py" "${root}/.github/workflows/draft-release.yml" release "${step}"
	}
	draft() { draft_step "Create Draft Release" "$@"; }

	expect "draft: created with packages" 0 '^gh release create v2\.10\.0 --draft .*--generate-notes .*a\.zip$' draft
	expect "draft: notes from the last lower release" 0 '--notes-start-tag v2\.9\.0 ' draft \
		STUB_RELEASES="v2.11.0 v2.9.0 v2.1.0" STUB_TAGS="v2.9.5"
	expect "draft: notes from the last lower tag" 0 '--notes-start-tag v2\.9\.5 ' draft \
		STUB_TAGS="v2 v2.10.0 v2.10.1 v2.9.5 v2.9.0 v3"
	expect "draft: first version" 0 'Notes start from the beginning' draft STUB_TAGS="v2 v2.10.0"
	expect "draft: existing draft updated" 0 '^gh release upload v2\.10\.0 --clobber ' draft STUB_VIEW=true
	expect "draft: published release left alone" 0 'already published' draft STUB_VIEW=false
	rm package/a.zip
	expect "draft: packages missing" 1 'No package artifacts' draft
	expect "draft: packages not needed" 0 '^gh release create v2\.10\.0 ' draft REQUIRE_PACKAGES=false
	expect "draft: tag on main" 0 '' draft_step "Check Branch"
	expect "draft: tag not on main" 1 "isn't on main" draft_step "Check Branch" STUB_STATUS=diverged
else
	echo "skipped: tag-merge.yml and draft-release.yml (need Python with PyYAML)"
fi

#	doxygen-pages.yml’s Check Pages step: which repositories’ docs are deployed

if python3 -c 'import yaml' 2> /dev/null; then
	pages_stub="${work}/pages-stub"
	mkdir -p "${pages_stub}"
	cat > "${pages_stub}/gh" <<'STUB'
#!/usr/bin/env bash
case "$2" in
	repos/o/r) [ -n "${STUB_PRIVATE}" ] && echo "${STUB_PRIVATE}" ;;
	repos/o/r/pages) [ "${STUB_SITE}" = "true" ] ;;
	*) echo "unexpected: $*" >&2; exit 1 ;;
esac
STUB
	chmod +x "${pages_stub}/gh"

	# check_pages <private: true, false, or empty if the API fails> <has a site> <private-pages>
	check_pages() {
		env PATH="${pages_stub}:${PATH}" GH_REPO=o/r STUB_PRIVATE="$1" STUB_SITE="$2" PRIVATE_PAGES="$3" \
			python3 "${root}/tests/run-step.py" "${root}/.github/workflows/doxygen-pages.yml" build "Check Pages"
	}

	expect "pages: public" 0 'output: published=true' check_pages false true false
	expect "pages: public without a site" 0 'output: published=false' check_pages false false false
	expect "pages: private with a site" 0 'output: published=false' check_pages true true false
	expect "pages: private says why" 0 'is private and its site would be public' check_pages true true false
	expect "pages: private without a site" 0 'output: published=false' check_pages true false false
	expect "pages: visibility unknown" 0 'output: published=false' check_pages '' true false
	expect "pages: private-pages" 0 'output: published=true' check_pages true true true
	expect "pages: private-pages without a site" 0 'output: published=false' check_pages true false true
	expect "pages: the deploy job obeys" 0 "^needs\.build\.outputs\.published == 'true'\$" python3 -c '
import sys, yaml
print(yaml.safe_load(open(sys.argv[1], encoding="utf-8"))["jobs"]["deploy"]["if"])' \
		"${root}/.github/workflows/doxygen-pages.yml"
else
	echo "skipped: doxygen-pages.yml (needs Python with PyYAML)"
fi

#	lint.yml’s hadolint step: which files it checks

if python3 -c 'import yaml' 2> /dev/null; then
	hadolint_stub="${work}/hadolint-stub"
	mkdir -p "${hadolint_stub}"
	cat > "${hadolint_stub}/hadolint" <<'STUB'
#!/usr/bin/env bash
[ "$*" = "--version" ] && exit
printf 'file: %s\n' "$@"
exit "${STUB_STATUS}"
STUB
	chmod +x "${hadolint_stub}/hadolint"

	# hadolint_step <the stub’s exit status>
	hadolint_step() {
		env PATH="${hadolint_stub}:${PATH}" STUB_STATUS="$1" \
			python3 "${root}/tests/run-step.py" "${root}/.github/workflows/lint.yml" lint hadolint
	}
	hadolint_files() { hadolint_step 0 | grep '^file: ' | LC_ALL=C sort | tr '\n' ','; }
	# Any failure will do: GNU `xargs` exits 123 for one, BSD’s exits 1.
	hadolint_fails() { ! hadolint_step 1; }

	repo="${work}/hadolint"
	new_repo "${repo}"
	cd "${repo}"
	touch README.md Dockerfile.untracked
	git add README.md
	expect "hadolint: no Dockerfile" 1 '::error::.*no Dockerfile is tracked' hadolint_step 0

	mkdir -p 'a b/c'
	touch Dockerfile Dockerfile.dev Dockerfile.dev.dockerignore 'a b/c/Dockerfile' 'a b/x.Dockerfile' 'a b/NotDockerfile'
	git add Dockerfile Dockerfile.dev Dockerfile.dev.dockerignore 'a b'
	expect "hadolint: every tracked Dockerfile" 0 '^file: Dockerfile,file: Dockerfile\.dev,file: a b/c/Dockerfile,file: a b/x\.Dockerfile,$' hadolint_files
	expect "hadolint: findings fail" 0 '^file: Dockerfile$' hadolint_fails
	cd "${root}"
else
	echo "skipped: hadolint (needs Python with PyYAML)"
fi

#	check-pins.sh, with canned answers from the registries

pins="${work}/pins"
mkdir -p "${pins}/bin" "${pins}/tools"
cat > "${pins}/bin/curl" <<'STUB'
#!/usr/bin/env bash
digest="sha256:$(printf 'a%.0s' {1..64})"
case "${!#}" in
	*/repos/example/tool/*)
		printf '[{"tag_name": "v1.10.0", "draft": false, "prerelease": false, "published_at": "2026-01-01T00:00:00Z", "assets": [{"name": "tool-1.10.0", "digest": "%s"}]}, {"tag_name": "v1.9.0", "draft": false, "prerelease": false, "published_at": "2025-01-01T00:00:00Z", "assets": []}]' "${digest}" ;;
	*/pypi/other/json)
		echo '{"releases": {"22.1.8": [{"yanked": false, "upload_time_iso_8601": "2026-01-01T00:00:00.5Z"}], "23.0.0": [{"yanked": false, "upload_time_iso_8601": "2026-02-01T00:00:00.5Z"}]}}' ;;
	*) exit 22 ;;
esac
STUB
chmod +x "${pins}/bin/curl"
printf 'uses: v9.9.9\nTOOL_VERSION: "v1.9.0"\n' > "${pins}/ci.yml"
echo 'pip install other==22.1.8' > "${pins}/install.txt"

# check_pins <pins.conf’s text> [<arguments>...]
check_pins() {
	printf '%s\n' "$1" > "${pins}/tools/pins.conf"
	shift
	env -u GH_TOKEN -u GITHUB_TOKEN PATH="${pins}/bin:${PATH}" \
		bash "${root}/tools/check-pins.sh" --conf "${pins}/tools/pins.conf" "$@"
}

pinned_tool='tool github example/tool pinned=ci.yml:TOOL_VERSION'
expect "pins: a pinned tool that’s behind" 1 '^tool +1\.9\.0 +1\.10\.0 +UPDATE$' check_pins "${pinned_tool}"
expect "pins: a pinned tool that’s current, and a new major" 0 '^other +22\.1\.8 +22\.1\.8 +ok \(23\.0\.0 is a new major\)$' \
	check_pins 'other pypi other major=22 pinned=install.txt:other=='
expect "pins: pinned file missing" 4 'nowhere\.yml is missing' check_pins 'tool github example/tool pinned=nowhere.yml:TOOL_VERSION'
expect "pins: pinned text missing" 4 "no version follows 'NOTHING'" check_pins 'tool github example/tool pinned=ci.yml:NOTHING'
expect "pins: pinned takes no digests" 4 'without .arm64. or .amd64.' check_pins "${pinned_tool} arm64=tool-{version}"
expect "pins: failed lookup without a record" 3 'NOTHING RECORDED' check_pins 'gone github example/gone'
expect "pins: failed lookup of a pinned tool" 2 'keeping recorded' check_pins 'gone github example/gone pinned=ci.yml:TOOL_VERSION'
expect "pins: an empty list" 4 'lists no tools' check_pins '# nothing'
expect "pins: --write records versions and digests" 1 '^tool +- +1\.10\.0 +UPDATE$' \
	check_pins $'tool github example/tool arm64=tool-{version}\nother pypi other pinned=install.txt:other==' --write
expect "pins: the record" 0 '^TOOL_SHA256_ARM64=a{64},TOOL_VERSION=1\.10\.0,$' \
	bash -c "grep -v '^#\|^CHECKED_AT' '${pins}/tools/.pins.lock' | tr '\n' ','"
expect "pins: recorded, so current" 0 '^tool +1\.10\.0 +1\.10\.0 +ok$' check_pins 'tool github example/tool arm64=tool-{version}'
expect "pins: --offline" 0 '^tool +1\.10\.0 +- +recorded$' check_pins 'tool github example/tool arm64=tool-{version}' --offline
expect "pins: this repository’s list is valid" 0 'googletest +[0-9.]+ +- +recorded' bash "${root}/tools/check-pins.sh" --offline

#	release.sh, in a clone whose major tag is older than the remote’s

release_remote="${work}/release.git"
release_clone="${work}/release"
git init -q --bare -b main "${release_remote}"
git clone -q "${release_remote}" "${release_clone}" 2> /dev/null

(
	cd "${release_clone}"
	git config user.name test
	git config user.email test@example.com
	git checkout -q -B main
	git commit -q --allow-empty -m one
	git tag -a v2 -m old
	git push -q origin main v2
	old="$(git rev-parse v2)"
	git commit -q --allow-empty -m two
	git tag -fa v2 -m new > /dev/null
	git push -q --force origin main v2
	git update-ref refs/tags/v2 "${old}"
)

release() { (cd "${release_clone}" && bash "${root}/tools/release.sh" "$@"); }
release_tag() { git --git-dir="${release_remote}" rev-parse "$1^{commit}"; }

expect "release: a stale major tag doesn't stop it" 0 'Tagging .* v2\.1\.0 and moving v2$' release 2.1.0 --dry-run
expect "release: tagged and pushed" 0 '' release 2.1.0
expect "release: version tag on main" 0 "^$(git -C "${release_clone}" rev-parse main)\$" release_tag v2.1.0
expect "release: major tag moved" 0 "^$(git -C "${release_clone}" rev-parse main)\$" release_tag v2
expect "release: an existing version refused" 1 'already exists' release 2.1.0

#	apply-settings.sh, as dry runs against a stub `gh` that knows one App

settings_stub="${work}/settings-stub"
mkdir -p "${settings_stub}"
cat > "${settings_stub}/gh" <<'STUB'
#!/usr/bin/env bash
echo "gh ${1:-} ${2:-}" >> "${STUB_LOG}"
case "$*" in
	"repo view"*) echo bitweeder/example ;;
	"api /apps/lucena-release --jq .id") echo 424242 ;;
	"api /apps/"*) echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;
	"api repos/bitweeder/example/rulesets?"*)
		while [ $# -gt 0 ] && [ "$1" != "--jq" ]; do shift; done
		jq -r "$2" <<<"${STUB_RULESETS:-[]}" ;;
	"api repos/bitweeder/example --jq "*)
		jq -r "$4" <<<"{\"visibility\": \"${STUB_VISIBILITY:-public}\", \"default_branch\": \"main\", \"homepage\": \"${STUB_HOMEPAGE:-}\", \"owner\": {\"type\": \"${STUB_OWNER_TYPE:-User}\", \"login\": \"bitweeder\"}}" ;;
	"api repos/bitweeder/example/pages") [ -n "${STUB_PAGES:-}" ] ;;
	"api repos/bitweeder/example/branches/main --jq .protection.enabled") echo "${STUB_CLASSIC:-false}" ;;
	# Like the real one, it prints an error’s body to stdout.
	"api repos/bitweeder/example/environments/release --jq "*)
		[ -n "${STUB_POLICIES:-}" ] || { echo '{"message":"Not Found"}'; exit 1; }
		echo true ;;
	"api repos/bitweeder/example/environments/release/deployment-branch-policies --jq "*)
		[ -n "${STUB_POLICIES:-}" ] || { echo '{"message":"Not Found"}'; exit 1; }
		jq -r "$4" <<<"{\"branch_policies\": ${STUB_POLICIES}}" ;;
	"secret list "*) [ -z "${STUB_SECRETS:-}" ] || tr ',' '\n' <<<"${STUB_SECRETS}" ;;
	"api user --jq .login") echo "${STUB_LOGIN:-bitweeder}" ;;
	"api user --jq "*) echo "${STUB_PLAN:-free}" ;;
	"api orgs/bitweeder --jq "*) [ -n "${STUB_PLAN:-}" ] && echo "${STUB_PLAN}" ;;
	*) echo "unexpected call: gh $*" >&2; exit 9 ;;
esac
STUB
chmod +x "${settings_stub}/gh"

settings() {
	rm -f "${work}/stub.log"
	env PATH="${settings_stub}:${PATH}" STUB_LOG="${work}/stub.log" \
		bash "${root}/tools/settings/apply-settings.sh" --dry-run --no-labels "$@"
}

# A dry run with the stub’s variables set, e.g. "STUB_VISIBILITY=private STUB_PLAN=pro".
in_state() {
	local -a stub_env
	read -r -a stub_env <<<"$1"
	shift
	env "${stub_env[@]}" bash -c "$(declare -f settings); work='${work}' settings_stub='${settings_stub}' root='${root}'; settings \"\$@\"" settings "$@"
}
# Succeeds if that dry run does, and its output doesn’t match the pattern. (A
# plain `settings … | grep` that expects no match also passes when the script
# fails.)
lacks() {
	local state="$1" pattern="$2" out
	shift 2
	out="$(in_state "${state}" "$@" 2>&1)" || { printf '%s\n' "${out}"; return 1; }
	if grep -Eq -- "${pattern}" <<<"${out}"; then
		printf '%s\n' "${out}"
		return 1
	fi
}

expect "settings: slug" 0 '"actor_id": 424242' settings --app-slug lucena-release
expect "settings: unknown slug" 1 'Pass its numeric App ID' settings --app-slug lucenaBAL
expect "settings: app id" 0 '"actor_id": 777' settings --app-id 777
expect "settings: app id asks no /apps" 0 '^0$' bash -c "grep -c '/apps' '${work}/stub.log' || true"
expect "settings: slug and id refused" 2 'not both' settings --app-slug lucena-release --app-id 777
expect "settings: id must be numeric" 2 'numeric App ID' settings --app-id lucena-release
expect "settings: no App warns" 0 'release App can.t bypass' settings
expect "settings: --no-app doesn't" 0 '' lacks STUB_VISIBILITY=public 'release App can.t bypass' --no-app

# The bodies a dry run prints, as one JSON value per ruleset.
ruleset_json() {
	settings "$@" | awk '/^\+ gh api .*rulesets/ {on=1; next} on && /^    / {sub(/^    /, ""); print; next} {on=0}' \
		| jq -s .
}

hygiene() { ruleset_json "$@" | jq -c '.[] | select(.name == "Merge Hygiene")'; }

# The named ruleset’s bypass list.
bypass_of() {
	local name="$1"
	shift
	ruleset_json "$@" | jq -c --arg n "${name}" '.[] | select(.name == $n) | .bypass_actors'
}

# The rule types in Merge Hygiene, space-separated.
hygiene_rules() { hygiene "$@" | jq -r '[.rules[].type] | join(" ")'; }

# A dry run against a repository that already has these rulesets.
with_rulesets() {
	local rulesets="$1"
	shift
	STUB_RULESETS="${rulesets}" settings "$@"
}

# The rules of every ruleset, as `target:rule`, one per line.
all_rules() { ruleset_json "$@" | jq -r '.[] | .target as $t | .rules[] | "\($t):\(.type)"'; }
repeated_rules() { all_rules "$@" | sort | uniq -d | wc -l | tr -d ' '; }

app_always='\{"actor_id":777,"actor_type":"Integration","bypass_mode":"always"\}'
admin_always='\{"actor_id":5,"actor_type":"RepositoryRole","bypass_mode":"always"\}'
admin_pr='\{"actor_id":5,"actor_type":"RepositoryRole","bypass_mode":"pull_request"\}'

expect "rulesets: signatures" 0 '"type":"required_signatures"' hygiene --app-id 777
expect "rulesets: checks from GitHub Actions" 0 '"context":"CI Result","integration_id":15368' hygiene --app-id 777
expect "rulesets: --check" 0 '"required_status_checks":\[\{"context":"A b","integration_id":15368\},\{"context":"C","integration_id":15368\}\]' hygiene --check "A b" --check C
expect "rulesets: not strict" 0 '"strict_required_status_checks_policy":false' hygiene --app-id 777
expect "rulesets: every rule" 0 '^branch:update branch:required_signatures branch:required_status_checks branch:deletion branch:non_fast_forward tag:deletion tag:update tag:creation $' bash -c "$(declare -f settings ruleset_json all_rules); work='${work}' settings_stub='${settings_stub}' root='${root}'; all_rules --app-id 777 | tr '\n' ' '"
expect "rulesets: no rule repeated" 0 '^0$' repeated_rules --app-id 777
expect "rulesets: Pull Requests Only bypass" 0 "^\\[${app_always},${admin_pr}\\]\$" bypass_of "Pull Requests Only" --app-id 777
expect "rulesets: Merge Hygiene binds admins" 0 "^\\[${app_always}\\]\$" bypass_of "Merge Hygiene" --app-id 777
expect "rulesets: no bypass for force pushes" 0 '^\[\]$' bypass_of "No force pushes or deletions" --app-id 777
expect "rulesets: Release Tags bypass" 0 "^\\[${app_always},${admin_always}\\]\$" bypass_of "Release Tags" --app-id 777
expect "rulesets: --app-tags-only, Release Tags" 0 "^\\[${app_always},${admin_always}\\]\$" bypass_of "Release Tags" --app-id 777 --app-tags-only
expect "rulesets: --app-tags-only, Pull Requests Only" 0 "^\\[${admin_pr}\\]\$" bypass_of "Pull Requests Only" --app-id 777 --app-tags-only
expect "rulesets: --app-tags-only, Merge Hygiene" 0 '^\[\]$' bypass_of "Merge Hygiene" --app-id 777 --app-tags-only
expect "rulesets: --app-tags-only with a slug" 0 "^\\[${admin_pr}\\]\$" bypass_of "Pull Requests Only" --app-slug lucena-release --app-tags-only
expect "rulesets: --app-tags-only needs the App" 2 'needs the App' settings --no-app --app-tags-only
expect "rulesets: --no-signatures" 0 '^required_status_checks$' hygiene_rules --no-signatures
expect "rulesets: --no-checks" 0 '^required_signatures$' hygiene_rules --no-checks
expect "rulesets: --check and --no-checks refused" 2 'not both' settings --check X --no-checks
expect "rulesets: no empty Merge Hygiene" 0 '^$' hygiene --no-app --no-checks --no-signatures
expect "rulesets: emptied Merge Hygiene deleted" 0 'DELETE repos/bitweeder/example/rulesets/11' with_rulesets '[{"id": 11, "name": "Merge Hygiene"}]' --no-app --no-checks --no-signatures
for option in --approvals --no-pull-request --admin-bypass; do
	expect "rulesets: ${option} removed" 2 'was removed in v3' settings "${option}" 1
done
expect "rulesets: Release Tags created" 0 'Creating ruleset .Release Tags.' settings --app-id 777
expect "rulesets: updated in place" 0 "Updating ruleset 'Merge Hygiene' \\(11\\)" with_rulesets '[{"id": 11, "name": "Merge Hygiene"}]' --app-id 777
expect "rulesets: the branch is protected first" 0 "^Creating ruleset 'Pull Requests Only'\$" bash -c "$(declare -f settings with_rulesets); work='${work}' settings_stub='${settings_stub}' root='${root}'; with_rulesets '[{\"id\": 11, \"name\": \"Merge Hygiene\"}]' --app-id 777 | grep ' ruleset ' | head -n 1"
expect "rulesets: release tags renamed" 0 "Updating ruleset 'Release Tags' \\(22\\)" with_rulesets '[{"id": 22, "name": "release tags"}]' --app-id 777
expect "rulesets: old default branch deleted" 0 'gh api --silent -X DELETE repos/bitweeder/example/rulesets/33' with_rulesets '[{"id": 33, "name": "default branch"}]' --app-id 777

expect "classic protection: warned about" 0 'main also has classic branch protection' in_state STUB_CLASSIC=true --app-id 777
expect "classic protection: no warning without any" 0 '' lacks STUB_CLASSIC=false 'classic branch protection' --app-id 777
expect "classic protection: no warning for a missing branch" 0 '' lacks 'STUB_CLASSIC={"message":"Branch_not_found"}' 'classic branch protection' --app-id 777
expect "classic protection: none of our business with --no-branch-ruleset" 0 '' lacks STUB_CLASSIC=true 'classic branch protection' --app-id 777 --no-branch-ruleset

# The `release` environment and its secrets.
main_policy='[{"id":1,"type":"branch","name":"main"}]'
expect "environment: created" 0 '^\+ gh api -X PUT repos/bitweeder/example/environments/release ' settings --app-id 777
expect "environment: main only" 0 '^\+ gh api --silent -X POST repos/bitweeder/example/environments/release/deployment-branch-policies -f name=main -f type=branch$' settings --app-id 777
expect "environment: a missing one has no policies to delete" 0 '' lacks STUB_VISIBILITY=public 'DELETE' --app-id 777
expect "environment: left alone when it's right" 0 '' lacks "STUB_POLICIES=${main_policy}" '^\+ .*environments' --app-id 777
expect "environment: other policies removed" 0 'DELETE repos/bitweeder/example/environments/release/deployment-branch-policies/2$' in_state 'STUB_POLICIES=[{"id":1,"type":"branch","name":"main"},{"id":2,"type":"branch","name":"*"}]' --app-id 777
expect "environment: a tag named main isn't the branch" 0 'POST .*deployment-branch-policies' in_state 'STUB_POLICIES=[{"id":3,"type":"tag","name":"main"}]' --app-id 777
expect "environment: none without the App or its secrets" 0 '' lacks STUB_VISIBILITY=public 'nvironment' --no-app
expect "env secret: stored there" 0 '^\+ gh secret set K --repo bitweeder/example --env release --body <value>$' settings --no-app --env-secret K=hidden
expect "env secret: value not shown" 0 '' lacks STUB_VISIBILITY=public 'hidden' --no-app --env-secret K=hidden
expect "env secret: from a file" 0 '^\+ gh secret set K --repo bitweeder/example --env release < k\.pem$' settings --no-app --env-secret K=@k.pem
expect "env secret: no repository copy to delete" 0 '' lacks STUB_SECRETS=KK 'secret delete' --no-app --env-secret K=x
expect "env secret: repository copy deleted last" 0 '^\+ gh secret delete K --repo bitweeder/example$' bash -c "$(declare -f settings); work='${work}' settings_stub='${settings_stub}' root='${root}'; export STUB_SECRETS=J,K; settings --no-app --env-secret K=x | grep '^+ gh secret' | tail -n 1"
expect "secret: in the repository" 0 '^\+ gh secret set K --repo bitweeder/example --body <value>$' settings --no-app --secret K=x
expect "env secret: the App's repository copy warned about" 0 'any branch can read it and push as the App' in_state STUB_SECRETS=RELEASE_APP_PRIVATE_KEY --app-id 777
expect "env secret: no warning once it's moved" 0 '' lacks STUB_SECRETS=RELEASE_APP_PRIVATE_KEY 'push as the App' --app-id 777 --env-secret RELEASE_APP_PRIVATE_KEY=x
expect "private free: env secret falls back, with a warning" 0 'K becomes a repository secret' in_state STUB_VISIBILITY=private --no-app --env-secret K=x
expect "private free: no environment" 0 '' lacks STUB_VISIBILITY=private 'environments/|--env ' --app-id 777 --env-secret K=x
expect "private pro: environment" 0 'environments/release' in_state "STUB_VISIBILITY=private STUB_PLAN=pro" --app-id 777

# The repository settings applied by default, and their options.
expect "repo: defaults in one edit" 0 '^\+ gh repo edit bitweeder/example --delete-branch-on-merge --enable-squash-merge --enable-merge-commit=false --enable-rebase-merge=false --squash-merge-commit-message pr-title --enable-wiki=false --enable-projects=false$' settings --no-app
expect "repo: description and homepage" 0 "^\\+ gh repo edit bitweeder/example --description A\\\\ project --homepage https://example.com --delete-branch-on-merge" settings --no-app --description "A project" --homepage https://example.com
expect "repo: old --delete-branch-on-merge still accepted" 0 '--delete-branch-on-merge --enable-squash-merge' settings --no-app --delete-branch-on-merge
expect "repo: opt-outs leave nothing to edit" 0 '' lacks STUB_VISIBILITY=public 'gh repo edit' --no-app --no-delete-branch-on-merge --all-merge-methods --wiki --projects
expect "repo: --all-merge-methods" 0 '' lacks STUB_VISIBILITY=public 'merge-commit|rebase' --no-app --all-merge-methods
expect "security: alerts" 0 '^\+ gh api --silent -X PUT repos/bitweeder/example/vulnerability-alerts$' settings --no-app
expect "security: security updates" 0 '^\+ gh api --silent -X PUT repos/bitweeder/example/automated-security-fixes$' settings --no-app
expect "security: push protection" 0 '"secret_scanning_push_protection": \{' settings --no-app
expect "security: --no-security" 0 '' lacks STUB_VISIBILITY=public 'vulnerability-alerts|secret_scanning' --no-app --no-security
expect "security: no vulnerability reporting by default" 0 '' lacks STUB_VISIBILITY=public 'private-vulnerability-reporting' --no-app
expect "security: --vulnerability-reporting" 0 'PUT repos/bitweeder/example/private-vulnerability-reporting' settings --no-app --vulnerability-reporting
expect "actions: read-only token" 0 '"default_workflow_permissions": "read"' settings --no-app
expect "actions: can't approve" 0 '"can_approve_pull_request_reviews": false' settings --no-app
expect "actions: --no-workflow-permissions" 0 '' lacks STUB_VISIBILITY=public 'actions/permissions' --no-app --no-workflow-permissions

# Public and private repositories: what the visibility and the owner’s plan allow.
expect "visibility: reported" 0 'Visibility: public · owner plan: free' settings --no-app
expect "visibility: unknown plan warns" 0 "couldn't read the owner's plan" in_state STUB_LOGIN=someone-else --no-app
expect "private free: rulesets skipped" 0 'Rulesets: skipped' in_state STUB_VISIBILITY=private --no-app
expect "private free: no ruleset calls" 0 '' lacks STUB_VISIBILITY=private 'rulesets' --app-id 777 --no-labels
expect "private free: labels still applied" 0 'gh label create version:major' bash -c "PATH='${settings_stub}':\$PATH STUB_LOG=/dev/null STUB_VISIBILITY=private bash '${root}/tools/settings/apply-settings.sh' --dry-run --no-app"
expect "private free: Pages skipped" 0 'Pages: skipped; the repository is private' in_state STUB_VISIBILITY=private --no-app --pages
expect "private free: --private-pages needs a paid plan" 0 'Pages: skipped; a private repository needs GitHub Pro' in_state STUB_VISIBILITY=private --no-app --pages --private-pages
expect "private free: no secret scanning" 0 'Security: no secret scanning' in_state STUB_VISIBILITY=private --no-app
expect "private free: Dependabot still on" 0 'PUT repos/bitweeder/example/vulnerability-alerts' in_state STUB_VISIBILITY=private --no-app
expect "private: no vulnerability reporting" 0 'public repositories only' in_state STUB_VISIBILITY=private --no-app --vulnerability-reporting
expect "internal counts as private" 0 'Rulesets: skipped' in_state STUB_VISIBILITY=internal --no-app
expect "private pro: rulesets applied" 0 "Creating ruleset 'Merge Hygiene'" in_state "STUB_VISIBILITY=private STUB_PLAN=pro" --no-app
expect "private pro: Pages skipped without --private-pages" 0 'Pages: skipped; the repository is private' in_state "STUB_VISIBILITY=private STUB_PLAN=pro" --no-app --pages
expect "private pro: --private-pages publishes" 0 'POST repos/bitweeder/example/pages' in_state "STUB_VISIBILITY=private STUB_PLAN=pro" --no-app --pages --private-pages
expect "private user account: no secret scanning even on Pro" 0 'Security: no secret scanning' in_state "STUB_VISIBILITY=private STUB_PLAN=pro" --no-app
expect "private organization: secret scanning tried" 0 'if the organization has GitHub Secret Protection' in_state "STUB_VISIBILITY=private STUB_OWNER_TYPE=Organization STUB_PLAN=team" --no-app
expect "public: --pages-homepage" 0 'gh repo edit bitweeder/example --homepage https://bitweeder.github.io/example' settings --no-app --pages --pages-homepage
expect "private: no --pages-homepage" 0 '' lacks STUB_VISIBILITY=private 'homepage' --no-app --pages --pages-homepage
expect "private: stale Pages homepage cleared" 0 "--homepage '' " in_state "STUB_VISIBILITY=private STUB_HOMEPAGE=https://bitweeder.github.io/example/" --no-app --pages --pages-homepage
expect "private: published site removed" 0 'DELETE repos/bitweeder/example/pages' in_state "STUB_VISIBILITY=private STUB_PAGES=1" --no-app --pages
expect "private: --private-pages keeps the site" 0 '' lacks "STUB_VISIBILITY=private STUB_PLAN=pro STUB_PAGES=1" 'DELETE' --no-app --pages --private-pages
expect "public: an unmanaged site is left alone" 0 '' lacks STUB_PAGES=1 'DELETE' --no-app

# Changing visibility.
expect "visibility: must be public or private" 2 'must be public or private' settings --visibility secret
expect "visibility: to private, then planned as private" 0 'visibility private --accept-visibility-change-consequences' settings --no-app --visibility private
expect "visibility: to private plans without rulesets" 0 'Rulesets: skipped' settings --no-app --visibility private
expect "visibility: to public, then planned as public" 0 'Security: secret scanning with push protection' in_state STUB_VISIBILITY=private --no-app --visibility public --pages
expect "visibility: unchanged" 0 'Already public' settings --no-app --visibility public
expect "visibility: asks, and stops without a yes" 1 'Not changed; nothing applied' bash -c "PATH='${settings_stub}':\$PATH STUB_LOG=/dev/null bash '${root}/tools/settings/apply-settings.sh' --no-app --visibility private < /dev/null"

#	The fixture

if [ "${1:-}" = "--fixture" ]; then
	gtest_args=()

	if [ -n "${FETCHCONTENT_SOURCE_DIR_GOOGLETEST:-}" ]; then
		gtest_args=("-DFETCHCONTENT_SOURCE_DIR_GOOGLETEST=${FETCHCONTENT_SOURCE_DIR_GOOGLETEST}")
	fi

	# What configuring may not change: compared before and after, so local
	# edits to the fixture don’t count.
	tree_before="$(git -C "${root}" diff HEAD -- tests/fixture; git -C "${root}" status --porcelain --untracked-files=no -- tests/fixture)"

	for kind in HEADER_ONLY LIBRARY; do
		build="${work}/fixture-${kind}"
		expect "fixture ${kind}: configure" 0 '' cmake -S "${root}/tests/fixture" -B "${build}" \
			-DCMAKE_BUILD_TYPE=Release -DLWF_KIND="${kind}" -DLUCENA_PACKAGE_SUFFIX=test \
			-DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
			"${gtest_args[@]+"${gtest_args[@]}"}"
		expect "fixture ${kind}: build" 0 '' cmake --build "${build}"
		expect "fixture ${kind}: test" 0 '100% tests passed' ctest --test-dir "${build}" -C Release --output-on-failure
		expect "fixture ${kind}: pack" 0 'generated' bash -c "cd '${build}' && cpack -C Release"
	done

	# A single-config build with no build type, whose configuration name is
	# empty. Twice, since the install test once deleted its own cache script.
	build="${work}/fixture-no-config"
	expect "no build type: configure" 0 '' env -u CMAKE_BUILD_TYPE cmake -G "Unix Makefiles" \
		-S "${root}/tests/fixture" -B "${build}" -DLWF_KIND=LIBRARY \
		"${gtest_args[@]+"${gtest_args[@]}"}"
	expect "no build type: build" 0 '' cmake --build "${build}"
	expect "no build type: test" 0 '100% tests passed' ctest --test-dir "${build}" --output-on-failure
	expect "no build type: test again" 0 '100% tests passed' ctest --test-dir "${build}" --output-on-failure

	# Another C++ version reaches the library, its tests and the installed
	# package’s consumer.
	build="${work}/fixture-cxx23"
	expect "C++23: configure" 0 '' cmake -S "${root}/tests/fixture" -B "${build}" \
		-DCMAKE_BUILD_TYPE=Release -DLWF_KIND=LIBRARY -DCMAKE_CXX_STANDARD=23 \
		-DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
		"${gtest_args[@]+"${gtest_args[@]}"}"
	expect "C++23: build" 0 '' cmake --build "${build}"
	expect "C++23: test" 0 '100% tests passed' ctest --test-dir "${build}" -C Release --output-on-failure
	expect "C++23: library and tests" 0 '^2$' \
		bash -c "jq -r '.[] | select(.file | test(\"/lwFixture(Test)?.cpp\$\")) | .command' '${build}/compile_commands.json' | grep -Ec 'std=c[+][+](23|2b)'"
	expect "C++23: the consumer" 0 'std=(c|gnu)[+][+](23|2b)' \
		grep -r 'CXX_FLAGS' "${build}/tests/lwFixtureInstall.FindPackage/Release/consumer" --include=flags.make

	# The Empty platform, in the build tree and in the installed package’s
	# consumer, which prints the platform it was given.
	build="${work}/fixture-empty"
	expect "platform EMPTY: configure" 0 '' cmake -S "${root}/tests/fixture" -B "${build}" \
		-DCMAKE_BUILD_TYPE=Release -DLWF_KIND=LIBRARY -DLUCENA_TARGET_PLATFORM=EMPTY \
		-DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
		"${gtest_args[@]+"${gtest_args[@]}"}"
	expect "platform EMPTY: build" 0 '' cmake --build "${build}"
	expect "platform EMPTY: test" 0 '100% tests passed' ctest --test-dir "${build}" -C Release --output-on-failure
	expect "platform EMPTY: replaces the system’s" 0 '' \
		bash -c "grep -q 'LWF_TARGET_OS_EMPTY=1' '${build}/compile_commands.json' && ! grep -q 'LWF_TARGET_OS_X11' '${build}/compile_commands.json'"
	expect "platform EMPTY: reaches the consumer" 0 'on Empty$' \
		"${build}/tests/lwFixtureInstall.FindPackage/Release/consumer/lwFixtureConsumer"
	expect "platform: an unknown name fails" 0 'use EMPTY, or leave it unset' \
		bash -c "! cmake -S '${root}/tests/fixture' -B '${work}/fixture-unknown' -DBUILD_TESTING=OFF -DLUCENA_TARGET_PLATFORM=Emtpy 2>&1"

	# compile_command <kind> <source’s file name>
	compile_command() {
		jq -r --arg f "/$2" '.[] | select(.file | endswith($f)) | .command' "${work}/fixture-$1/compile_commands.json"
	}
	# lacks_option <kind> <source> <extended regex>
	lacks_option() {
		local command
		command="$(compile_command "$1" "$2")"
		[ -n "${command}" ] && ! grep -Eq -- "$3" <<<"${command}"
	}

	expect "flag defaults: -Os in Release" 0 ' -Os ' compile_command LIBRARY lwFixture.cpp
	expect "flag defaults: -O3 replaced" 0 '' lacks_option LIBRARY lwFixture.cpp ' -O3 '
	expect "flag defaults: GoogleTest gets them too" 0 ' -Os ' compile_command LIBRARY gtest-all.cc
	expect "target defaults: warnings" 0 ' -Wshadow ' compile_command LIBRARY lwFixture.cpp
	if grep -qs 'CMAKE_CXX_COMPILER_ID "GNU"' "${work}"/fixture-LIBRARY/CMakeFiles/*/CMakeCXXCompiler.cmake; then
		expect "target defaults: no ABI notes from GCC" 0 ' -Wno-psabi ' compile_command LIBRARY lwFixture.cpp
	else
		echo "skipped: no ABI notes from GCC (needs GCC)"
	fi

	expect "target defaults: not for GoogleTest" 0 '' lacks_option LIBRARY gtest-all.cc ' -ffunction-sections '
	expect "target defaults: LTO" 0 ' -flto' compile_command LIBRARY lwFixtureTest.cpp
	expect "target defaults: NO_LTO" 0 '' lacks_option LIBRARY lwFixture.cpp ' -flto'

	expect "base options" 0 ' -Wall -pedantic ' compile_command LIBRARY lwFixtureTest.cpp
	expect "base options: only where asked for" 0 '' lacks_option LIBRARY lwFixture.cpp ' -Wall '
	# What `lucena_discover_tests` passes on, with a stand-in for CMake’s own
	# function: where that writes the timeout differs between CMake versions.
	cat > "${work}/discover.cmake" <<'SCRIPT'
include ("${MODULE}")
function (gtest_discover_tests)
	message ("passed: ${ARGN}")
endfunction()
lucena_discover_tests (${ARGS})
SCRIPT
	discover() { cmake "-DMODULE=${root}/cmake/LucenaGoogleTest.cmake" "-DARGS=$1" -P "${work}/discover.cmake"; }
	expect "discovery: 60 seconds by default" 0 '^passed: t;TEST_PREFIX;p\.;DISCOVERY_TIMEOUT;60$' discover 't;TEST_PREFIX;p.'
	expect "discovery: a caller’s own timeout wins" 0 '^passed: t;DISCOVERY_TIMEOUT;5$' discover 't;DISCOVERY_TIMEOUT;5'
	expect "discovery: arguments are passed on" 0 'lwf\.' ctest --test-dir "${work}/fixture-LIBRARY" -N

	if command -v clang-format > /dev/null; then
		expect "format-dry: clean" 0 'files are formatted' cmake --build "${work}/fixture-LIBRARY" --target format-dry

		# On a copy, with one line spoiled.
		mkdir -p "${work}/unformatted/tests"
		cp -R "${root}/cmake" "${work}/unformatted/"
		cp -R "${root}/tests/fixture" "${work}/unformatted/tests/"
		echo 'int   badly_formatted ;' >> "${work}/unformatted/tests/fixture/src/lwFixture.cpp"
		expect "format-dry: configure a badly formatted copy" 0 '' \
			cmake -S "${work}/unformatted/tests/fixture" -B "${work}/unformatted/b" -DBUILD_TESTING=OFF
		expect "format-dry: a badly formatted file fails" 0 '1 of [0-9]+ files need formatting' \
			bash -c "! cmake --build '${work}/unformatted/b' --target format-dry 2>&1"
	else
		echo "skipped: format-dry (needs clang-format)"
	fi

	# A project and the subproject it builds both ask for the format targets.
	nested_dir="${work}/nested"
	mkdir -p "${nested_dir}/sub"
	touch "${nested_dir}/top.cpp" "${nested_dir}/sub/sub.cpp"
	printf '%s\n' 'cmake_minimum_required (VERSION 3.30)' 'project (sub LANGUAGES NONE)' \
		"include (\"${root}/cmake/LucenaFormat.cmake\")" \
		'lucena_add_format_targets (PATTERNS *.cpp)' > "${nested_dir}/sub/CMakeLists.txt"
	# shellcheck disable=SC2016 # CMake expands these, not the shell
	printf '%s\n' 'cmake_minimum_required (VERSION 3.30)' 'project (nested LANGUAGES NONE)' \
		'set (CLANG_FORMAT_EXE "${CMAKE_COMMAND}" CACHE FILEPATH "")' 'add_subdirectory (sub)' \
		'if (TARGET format)' 'message (FATAL_ERROR "the subproject added format")' 'endif ()' \
		"include (\"${root}/cmake/LucenaFormat.cmake\")" 'lucena_add_format_targets (PATTERNS top.cpp)' \
		'if (NOT TARGET format OR NOT TARGET format-dry)' 'message (FATAL_ERROR "no format targets")' 'endif ()' \
		'message (STATUS "config=${CLANG_FORMAT_CONFIG}")' > "${nested_dir}/CMakeLists.txt"
	expect "format: only the top-level project’s" 0 'config=.*/nested/\.clang-format$' cmake -S "${nested_dir}" -B "${nested_dir}/b"

	# Two projects side by side under one parent, as when a client fetches two
	# Lucena libraries: each needs the modules’ variables in its own scope.
	siblings_dir="${work}/siblings"
	mkdir -p "${siblings_dir}/a" "${siblings_dir}/b"

	for sibling in a b; do
		# shellcheck disable=SC2016 # CMake expands these, not the shell
		printf '%s\n' 'cmake_minimum_required (VERSION 3.30)' "project (${sibling} LANGUAGES CXX)" \
			"list (APPEND CMAKE_MODULE_PATH \"${root}/cmake\")" \
			'include (LucenaProject)' \
			'include (LucenaTargetDefaults)' \
			'if (LUCENA_MSVC_FRONTEND AND LUCENA_BASE_OPTIONS AND CMAKE_INSTALL_INCLUDEDIR)' \
			'message (STATUS "${PROJECT_NAME} is set up")' \
			'endif ()' > "${siblings_dir}/${sibling}/CMakeLists.txt"
	done

	printf '%s\n' 'cmake_minimum_required (VERSION 3.30)' 'project (siblings LANGUAGES CXX)' \
		'add_subdirectory (a)' 'add_subdirectory (b)' > "${siblings_dir}/CMakeLists.txt"
	expect "modules: the second of two sibling projects is set up" 0 'b is set up$' cmake -S "${siblings_dir}" -B "${siblings_dir}/build"

	# The C++ version, passed on from a project to its subproject and its
	# users. `ID`, `VARIANT` and `VERSION` stand in for another compiler: only
	# CMake reads them, and nothing is built.
	std_dir="${work}/cxx-standard"
	mkdir -p "${std_dir}/sub"
	# shellcheck disable=SC2016 # CMake expands these, not the shell
	printf '%s\n' 'cmake_minimum_required (VERSION 3.30)' 'project (standard LANGUAGES CXX)' \
		"list (APPEND CMAKE_MODULE_PATH \"${root}/cmake\")" \
		'if (ID)' 'set (CMAKE_CXX_COMPILER_ID ${ID})' 'set (CMAKE_CXX_COMPILER_FRONTEND_VARIANT ${VARIANT})' \
		'set (CMAKE_CXX_COMPILER_VERSION ${VERSION})' 'set (CMAKE_CXX_SIMULATE_VERSION ${VERSION})' 'endif ()' \
		'include (LucenaProject)' 'lucena_project_defaults (MSVC_LATEST)' 'add_subdirectory (sub)' \
		'add_library (user OBJECT user.cpp)' 'target_link_libraries (user PRIVATE sub)' \
		'lucena_target_cxx_standard (user PRIVATE)' 'get_target_property (own user CXX_STANDARD)' \
		'message (STATUS "chosen=${LUCENA_CXX_STANDARD} own=${own}")' \
		'file (GENERATE OUTPUT flags.txt CONTENT "[$<TARGET_PROPERTY:user,COMPILE_OPTIONS>][$<TARGET_PROPERTY:user,COMPILE_FEATURES>]\n" TARGET user)' \
		> "${std_dir}/CMakeLists.txt"
	# shellcheck disable=SC2016 # CMake expands these, not the shell
	printf '%s\n' 'project (sub LANGUAGES CXX)' 'include (LucenaProject)' \
		'lucena_project_defaults (CXX_STANDARD 20 MSVC_LATEST)' 'add_library (sub INTERFACE)' \
		'lucena_target_cxx_standard (sub INTERFACE MINIMUM 20 MSVC_MINIMUM ${MSVC_MINIMUM})' > "${std_dir}/sub/CMakeLists.txt"
	touch "${std_dir}/user.cpp"
	cxx_standard() {
		rm -rf "${std_dir}/b"
		cmake -S "${std_dir}" -B "${std_dir}/b" -DMSVC_MINIMUM=19.40 "$@" 2>&1 && cat "${std_dir}/b/flags.txt"
	}
	# The message, on one line, if it fails as it should.
	cxx_standard_fails() {
		local out
		rm -rf "${std_dir}/b"
		! out="$(cmake -S "${std_dir}" -B "${std_dir}/b" "$@" 2>&1)" && tr -s '\n ' ' ' <<<"${out}"
	}
	as_msvc=(-DID=MSVC -DVARIANT=MSVC -DVERSION=19.52.1)
	as_clang_cl=(-DID=Clang -DVARIANT=MSVC -DVERSION=19.52)
	expect "C++ version: the project’s default, for its subproject too" 0 '^\[;*\]\[(cxx_std_26;?)+\]$' cxx_standard
	expect "C++ version: CMAKE_CXX_STANDARD" 0 '^\[;*\]\[(cxx_std_23;?)+\]$' cxx_standard -DCMAKE_CXX_STANDARD=23
	expect "C++ version: LUCENA_CXX_STANDARD wins" 0 '^\[;*\]\[(cxx_std_23;?)+\]$' \
		cxx_standard -DCMAKE_CXX_STANDARD=17 -DLUCENA_CXX_STANDARD=23
	expect "C++ version: too old" 0 'sub needs C\+\+20 or later' \
		cxx_standard_fails -DCMAKE_CXX_STANDARD=17
	expect "C++ version: C++98 is older" 0 'sub needs C\+\+20 or later' \
		cxx_standard_fails -DCMAKE_CXX_STANDARD=98
	expect "C++ version: MSVC, by default" 0 '^\[(/std:c\+\+latest;?)+\]\[;*\]$' cxx_standard "${as_msvc[@]}"
	expect "C++ version: MSVC, C++23" 0 '^\[;*(/std:c\+\+23;*)+\]\[;*\]$' cxx_standard "${as_msvc[@]}" -DCMAKE_CXX_STANDARD=23
	expect "C++ version: MSVC, one flag only" 0 'chosen=23 own=own-NOTFOUND' cxx_standard "${as_msvc[@]}" -DCMAKE_CXX_STANDARD=23
	expect "C++ version: MSVC before its C++23 mode" 0 '^\[;*(/std:c\+\+latest;*)+\]\[;*\]$' \
		cxx_standard -DID=MSVC -DVARIANT=MSVC -DVERSION=19.44 -DCMAKE_CXX_STANDARD=23
	expect "C++ version: clang-cl, by default" 0 '^\[(/std:c\+\+latest;?)+\]\[;*\]$' cxx_standard "${as_clang_cl[@]}"
	expect "C++ version: clang-cl, C++23" 0 '^\[;*(/clang:-std=c\+\+23;*)+\]\[;*\]$' \
		cxx_standard "${as_clang_cl[@]}" -DCMAKE_CXX_STANDARD=23
	expect "C++ version: MSVC too old" 0 'sub needs MSVC 14\.60 or later' \
		cxx_standard_fails "${as_msvc[@]}" -DMSVC_MINIMUM=19.60
	expect "C++ version: MSVC too old for clang-cl" 0 'sub needs MSVC 14\.60 or later' \
		cxx_standard_fails "${as_clang_cl[@]}" -DMSVC_MINIMUM=19.60

	# A stand-in GoogleTest in a local repository, so this needs no network.
	mirror="${work}/googletest-mirror"
	mkdir -p "${mirror}" "${work}/mirrored"
	echo 'message (STATUS "from the mirror")' > "${mirror}/CMakeLists.txt"
	git -C "${mirror}" init -q
	git -C "${mirror}" add -A
	git -C "${mirror}" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -qm stand-in
	git -C "${mirror}" -c tag.gpgsign=false tag v1.18.0
	printf '%s\n' 'cmake_minimum_required (VERSION 3.30)' 'project (mirrored LANGUAGES NONE)' \
		"include (\"${root}/cmake/LucenaGoogleTest.cmake\")" 'lucena_fetch_googletest ()' > "${work}/mirrored/CMakeLists.txt"
	expect "googletest: from a mirror" 0 'from the mirror' \
		cmake -S "${work}/mirrored" -B "${work}/mirrored/b" "-DLUCENA_GOOGLETEST_REPOSITORY=file://${mirror}"

	# Only GitHub’s own HTTPS URLs change, and only when asked. The variables
	# are unset first, in case this machine sets one.
	git_url() {
		local url="$1"
		shift
		env -u LUCENA_GIT_SSH "$@" "-DURL=${url}" -P "${work}/git-url.cmake"
	}
	# shellcheck disable=SC2016 # CMake expands these, not the shell
	printf '%s\n' "include (\"${root}/cmake/LucenaGitUrl.cmake\")" \
		'lucena_git_url (url "${URL}")' 'message (STATUS "url=${url}")' > "${work}/git-url.cmake"
	github='https://github.com/bitweeder/lucenaFoo.git'
	expect "git url: unchanged by default" 0 "url=${github}\$" git_url "${github}" cmake
	expect "git url: SSH from a CMake variable" 0 'url=ssh://git@github\.com/bitweeder/lucenaFoo\.git$' \
		git_url "${github}" cmake -DLUCENA_GIT_SSH=ON
	expect "git url: SSH from the environment" 0 'url=ssh://git@github\.com/bitweeder/lucenaFoo\.git$' \
		git_url "${github}" LUCENA_GIT_SSH=ON cmake
	expect "git url: the CMake variable wins" 0 "url=${github}\$" \
		git_url "${github}" LUCENA_GIT_SSH=ON cmake -DLUCENA_GIT_SSH=OFF
	expect "git url: other hosts are left alone" 0 'url=https://example\.com/https://github\.com/a\.git$' \
		git_url 'https://example.com/https://github.com/a.git' cmake -DLUCENA_GIT_SSH=ON

	# A dependency whose `version.txt` says which tag was fetched.
	ref_dep="${work}/ref-dep"
	ref_dir="${work}/git-ref"
	new_repo "${ref_dep}"
	ref_release() {
		echo "$1" > "${ref_dep}/version.txt"
		git -C "${ref_dep}" add version.txt
		git -C "${ref_dep}" commit -qm "$1"
		git -C "${ref_dep}" -c tag.gpgsign=false tag -a "$1" -m "$1"
	}
	for tag in v1.2.9 v1.2.10 v1.2.11-rc1 v1.2 v1.20.30 v1.3.0; do ref_release "${tag}"; done
	mkdir -p "${ref_dir}"
	# shellcheck disable=SC2016 # CMake expands these, not the shell
	printf '%s\n' 'cmake_minimum_required (VERSION 3.30)' 'project (ref LANGUAGES NONE)' \
		'include (FetchContent)' "include (\"${root}/cmake/LucenaGitRef.cmake\")" \
		'lucena_git_ref (ref lucenaFoo "${URL}" "${REF}")' 'message (STATUS "ref=${ref}")' \
		'if (FETCH)' 'FetchContent_Declare (lucenaFoo GIT_REPOSITORY "${URL}" GIT_TAG "${ref}" GIT_SHALLOW TRUE)' \
		'FetchContent_MakeAvailable (lucenaFoo)' 'file (READ "${lucenafoo_SOURCE_DIR}/version.txt" got)' \
		'message (STATUS "got=${got}")' 'endif ()' > "${ref_dir}/CMakeLists.txt"
	git_ref() {
		local build="$1" ref="$2"
		shift 2
		cmake -S "${ref_dir}" -B "${ref_dir}/${build}" "-DURL=file://${ref_dep}" "-DREF=${ref}" "$@"
	}
	expect "git ref: newest patch release" 0 'ref=v1\.2\.10$' git_ref b1 v1.2 -DFETCH=ON
	expect "git ref: says what it uses" 0 'lucenaFoo v1\.2: using v1\.2\.10$' git_ref b1 v1.2
	expect "git ref: an exact tag is left alone" 0 'ref=v1\.2\.9$' git_ref b2 v1.2.9
	expect "git ref: a branch is left alone" 0 'ref=main$' git_ref b2 main
	expect "git ref: a major version is left alone" 0 'ref=v1$' git_ref b2 v1
	expect "git ref: no such minor version" 0 'has no v1\.4 release' git_ref b2 v1.4
	expect "git ref: a local checkout needs no lookup" 0 'ref=v1\.2$' \
		git_ref b3 v1.2 "-DFETCHCONTENT_SOURCE_DIR_LUCENAFOO=${ref_dep}"
	ref_release v1.2.11
	expect "git ref: updates can be turned off" 0 'ref=v1\.2\.10$' \
		git_ref b1 v1.2 -DFETCHCONTENT_UPDATES_DISCONNECTED=ON
	expect "git ref: an existing build directory moves on" 0 'got=v1\.2\.11$' \
		git_ref b1 v1.2 -DFETCHCONTENT_UPDATES_DISCONNECTED=OFF
	mv "${ref_dep}" "${ref_dep}-gone"
	expect "git ref: unreachable, so the last one found" 0 'using v1\.2\.11, the last one found; couldn.*t read' \
		git_ref b1 v1.2
	expect "git ref: the build still works then" 0 'got=v1\.2\.11$' git_ref b1 v1.2
	expect "git ref: unreachable, with none found before" 0 'no patch release found; couldn.*t read' git_ref b4 v1.2
	expect "git ref: fully disconnected" 0 'using v1\.2\.11, the last one found; FetchContent is' \
		git_ref b1 v1.2 -DFETCHCONTENT_FULLY_DISCONNECTED=ON

	# LucenaIdeSources only acts under Xcode, so claim to be that; the file
	# list and the target don’t need it.
	ide_dir="${work}/ide"
	mkdir -p "${ide_dir}/include/a/b" "${ide_dir}/tests" "${ide_dir}/other"
	touch "${ide_dir}/include/a/b/x.inc" "${ide_dir}/tests/CMakeLists.txt" "${ide_dir}/tests/.DS_Store" "${ide_dir}/other/y.cpp" "${ide_dir}/README.md"
	# shellcheck disable=SC2016 # CMake expands these, not the shell
	printf '%s\n' 'cmake_minimum_required (VERSION 3.30)' 'project (ide LANGUAGES NONE)' \
		"include (\"${root}/cmake/LucenaIdeSources.cmake\")" \
		'lucena_add_ide_sources (none)' 'set (CMAKE_GENERATOR "Xcode")' \
		'lucena_add_ide_sources (usual)' 'lucena_add_ide_sources (chosen PATTERNS other/*.cpp)' \
		'foreach (t IN ITEMS usual chosen)' 'get_target_property (s ${t} SOURCES)' 'list (TRANSFORM s REPLACE "${PROJECT_SOURCE_DIR}/" "")' \
		'message (STATUS "${t}=${s}")' 'endforeach ()' \
		'if (TARGET none)' 'message (FATAL_ERROR "a target without Xcode")' 'endif ()' > "${ide_dir}/CMakeLists.txt"
	expect "ide sources: the usual places" 0 'usual=include/a/b/x\.inc;tests/CMakeLists\.txt;CMakeLists\.txt;README\.md$' cmake -S "${ide_dir}" -B "${ide_dir}/b"
	expect "ide sources: chosen patterns" 0 'chosen=other/y\.cpp;CMakeLists\.txt;README\.md$' cmake -S "${ide_dir}" -B "${ide_dir}/b"

	# A second, bare project: a caller’s own override wins, and a subproject’s
	# flags are left to the top-level project.
	flags_dir="${work}/flags"
	mkdir -p "${flags_dir}/sub"
	touch "${flags_dir}/own.cmake"
	# shellcheck disable=SC2016 # CMake expands these, not the shell
	printf '%s\n' 'cmake_minimum_required (VERSION 3.30)' \
		"list (APPEND CMAKE_MODULE_PATH \"${root}/cmake\")" \
		'if (NOT NO_INCLUDE)' 'include (LucenaFlagDefaults)' 'endif ()' 'project (flags LANGUAGES CXX)' \
		'message (STATUS "release=${CMAKE_CXX_FLAGS_RELEASE}")' \
		'add_subdirectory (sub)' > "${flags_dir}/CMakeLists.txt"
	# shellcheck disable=SC2016
	printf '%s\n' 'include (LucenaFlagDefaults)' 'project (sub LANGUAGES CXX)' \
		'message (STATUS "sub override=[${CMAKE_USER_MAKE_RULES_OVERRIDE_CXX}]")' > "${flags_dir}/sub/CMakeLists.txt"
	expect "flag defaults: applied" 0 'release=-Os' cmake -S "${flags_dir}" -B "${flags_dir}/b1"
	expect "flag defaults: a caller’s own override wins" 0 'release=-O3' \
		cmake -S "${flags_dir}" -B "${flags_dir}/b2" "-DCMAKE_USER_MAKE_RULES_OVERRIDE_CXX=${flags_dir}/own.cmake"
	expect "flag defaults: subproject leaves them alone" 0 'sub override=\[\]' cmake -S "${flags_dir}" -B "${flags_dir}/b3" -DNO_INCLUDE=ON

	# The matrix workflow’s own `cmake -P` steps, as a Linux entry runs them.
	if python3 -c 'import yaml' 2> /dev/null; then
		steps_ws="${work}/matrix-steps"
		mkdir -p "${steps_ws}"
		(cd "${root}" && git ls-files -z --cached --others --exclude-standard | xargs -0 -I{} cp --parents {} "${steps_ws}/")
		expect "cmake-matrix.yml steps" 0 '^ok: packages' \
			python3 "${root}/tests/run-matrix-steps.py" "${root}/.github/workflows/cmake-matrix.yml" "${steps_ws}"
	else
		echo "skipped: cmake-matrix.yml steps (needs Python with PyYAML)"
	fi

	tree_after="$(git -C "${root}" diff HEAD -- tests/fixture; git -C "${root}" status --porcelain --untracked-files=no -- tests/fixture)"
	expect "fixture: configuring left the tree alone" 0 '' test "${tree_before}" = "${tree_after}"
fi

echo
echo "${passes} passed, ${failures} failed"
[ "${failures}" -eq 0 ]
