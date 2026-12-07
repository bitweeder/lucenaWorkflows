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
# With `--fixture`, it also configures, builds, tests and packs
# `tests/fixture` as a header-only and as a compiled library, and runs
# `cmake-matrix.yml`'s own steps on it (`run-matrix-steps.py`; GoogleTest is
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
echo stray > stray.txt
expect "untracked files refused" 1 'Unexpected changes' version_commit BUMP=patch MESSAGE=x
rm stray.txt

#	The fixture

if [ "${1:-}" = "--fixture" ]; then
	gtest_args=()

	if [ -n "${FETCHCONTENT_SOURCE_DIR_GOOGLETEST:-}" ]; then
		gtest_args=("-DFETCHCONTENT_SOURCE_DIR_GOOGLETEST=${FETCHCONTENT_SOURCE_DIR_GOOGLETEST}")
	fi

	# What configuring may not change: compared before and after, so local
	# edits to the fixture don't count.
	tree_before="$(git -C "${root}" diff HEAD -- tests/fixture; git -C "${root}" status --porcelain --untracked-files=no -- tests/fixture)"

	for kind in HEADER_ONLY LIBRARY; do
		build="${work}/fixture-${kind}"
		expect "fixture ${kind}: configure" 0 '' cmake -S "${root}/tests/fixture" -B "${build}" \
			-DCMAKE_BUILD_TYPE=Release -DLWF_KIND="${kind}" -DLUCENA_PACKAGE_SUFFIX=test \
			"${gtest_args[@]+"${gtest_args[@]}"}"
		expect "fixture ${kind}: build" 0 '' cmake --build "${build}"
		expect "fixture ${kind}: test" 0 '100% tests passed' ctest --test-dir "${build}" -C Release --output-on-failure
		expect "fixture ${kind}: pack" 0 'generated' bash -c "cd '${build}' && cpack -C Release"
	done

	# The matrix workflow's own `cmake -P` steps, as a Linux entry runs them.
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
