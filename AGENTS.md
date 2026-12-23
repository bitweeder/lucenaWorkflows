# AGENTS.md

This file provides guidance to coding agents when working with code in this repository.

## What this is

Shared GitHub workflows, composite actions, CMake modules and settings scripts for Lucena projects; `README.md` describes each piece and how projects use it. Projects pin a major tag (`@v2`), so everything here is a public interface: inside a major version, only add inputs, options and outputs, with defaults that keep the old behaviour. Anything else needs a new major version (see Versioning in `README.md`). lucenaBAL is the reference consumer, and the Copier template lucenaRepoT writes the callers for new projects; a change here usually needs matching changes there.

## Layout and conventions

- `.github/workflows/`: the reusable workflows (`on: workflow_call`), plus `self-test.yml`, this repository’s own CI. Each file’s header documents its inputs and shows a caller; keep it current.
- `actions/<name>/`: composite actions. Scripts the workflows need live beside an action and are reached through `GITHUB_ACTION_PATH`, because a reusable workflow’s checkout is the caller’s repository, not this one. Workflows refer to the actions as `bitweeder/lucenaWorkflows/actions/<name>@v2`; a reusable workflow can’t name its own ref, so they run the actions as `v2` has them. That’s also why neither this repository nor any caller can require SHA-pinned actions in its Actions settings (the policy applies to the repository where the run happens, nested actions included); pin every third-party action by hand instead.
- `cmake/`: modules (`include (LucenaX)`) and `cmake -P` scripts (`LucenaSetVersion.cmake`, `LucenaFormatRun.cmake`, `LucenaInstallTestRun.cmake`). Functions are `lucena_*` and variables `LUCENA_*`. There’s deliberately no top-level `CMakeLists.txt`, so `FetchContent_MakeAvailable` only downloads the repository.
- `tools/settings/apply-settings.sh` applies the GitHub settings the workflows expect (labels, rulesets, Pages, variables, secrets) with `gh`. Settings changes are always scripts the maintainer runs by hand, never applied from an agent session. `self.sh` holds this repository’s own settings. `tools/release.sh` tags a release and force-pushes the major tag that callers pin; only the maintainer runs it. Merging a pull request labeled `version:minor` or `version:patch` does the same once `Self Test` passes, so never add those labels yourself.
- `tools/check-pins.sh` reports which pinned tools have a newer release; `tools/pins.conf` lists this repository’s. Run it before a release, and add a line when you pin something new. lucenaRepoT’s template holds an exact copy of the script for projects that ask for it, and its `Self Test` compares that with `v2`’s, so copy a change there too.
- `tests/run-tests.sh` tests the scripts offline; `tests/fixture/` is a small project that uses every module.
- Actions are pinned to full commit SHAs, with the tag in a comment; update both together. Dependabot watches them.
- Never make a git commit on your own: leave every change uncommitted for the maintainer to review.
- Commit IDs can be 40 or 64 digits: this repository and lucenaRepoT use SHA-256, lucenaBAL and docker-claude SHA-1. Running the tests with `GIT_DEFAULT_HASH=sha256` covers the first.
- License: University of Illinois/NCSA. Keep the existing file header blocks.

## Behaviour that callers depend on

These came out of lucenaBAL’s CI and were confirmed there; keep them when changing the code:
- `CI Result` (`actions/ci-result`) is the only check a ruleset should require. A skipped matrix never reports its per-entry checks, so requiring those makes GitHub wait forever.
- `changes.yml` compares a branch with its merge base on the main branch, not just its latest push, because the head commit’s checks stand for the whole branch. On the main branch it compares with `github.event.before`, and it defers a merge that `bump-version.yml` will bump. The bump commit’s run would cancel the merge commit’s anyway, marking it failed. Any doubt runs the tests.
- `bump-version.yml` runs on pushes to the main branch, not on `pull_request_target`. GitHub blocks that trigger on public repositories unless an Actions policy allows it (since December 2026), and it runs with write access even for pull requests from forks. `actions/merged-pr` finds the pull request a push merged through the API, with retries, since the association can lag the push. A push by a bot (the App’s bump and release commits) or one that merged nothing (a direct push) isn’t bumped. `changes.yml` uses the same action for its deferral, so the two agree. `pull_request_target` callers still work; either way, check out only the main branch, and read nothing from the pull request but its number and labels.
- `changes.yml` and `bump-version.yml` must agree on which merges are bumped, for every label and `default-bump`: a merge that’s deferred but not bumped is never tested. `tests/run-tests.sh` compares them.
- `branch-workflow` skips the main branch’s tests only for files a branch’s run has already passed (`tested-branch.sh` lists the conditions): identical trees, a run whose `lint` job ran, and nothing on top but the App’s version bump. A release commit is always tested, because its run builds the packages. The new version number itself isn’t compiled until the next branch or release.
- `deferred` means that a bump commit follows, docs-only merges included with `tag-labeled`. lucenaRepoT’s `docs.yml` publishes nothing for a deferred merge, so a wrong `true` loses the docs.
- Tags come last (“Releases” in `README.md`). `tested-run.sh` and `tested-branch.sh` need the `lint` job to have run (`run-passed.sh`), not only `CI Result` to have passed, because that also passes when the tests were skipped or deferred. When in doubt they run the tests.
- `changes.yml` and `draft-release.yml` declare no `permissions`: asking for `actions: read` would stop every caller that doesn’t grant it.
- `tag-merge.yml` and `draft-release.yml` keep their scripts inline, because this repository runs them before `v2` has any action added with them.
- Pushes made with `GITHUB_TOKEN` start no workflows, so the bump and tag pushes use a GitHub App token, whose pushes do. Classic branch protection can’t let an App bypass required checks; rulesets can.
- `version-commit.sh` restarts from the remote branch when a push is rejected, rather than rebasing over version lines. It refuses changes beyond the files `LucenaSetVersion.cmake` reports. It also pushes the commit before the tag, so a tag never points at a commit the branch lacks.
- `cmake-matrix.yml`’s Windows entries use Ninja inside the Visual Studio environment, because the Visual Studio generator makes configure several times slower. Configure saves that environment to `environment_script_output.txt`, and every later step that compiles or runs `ctest` must replay it, including any step that builds a consumer.
- Every step reads its inputs into CMake variables before the replay, which resets every variable in the dump and cuts a multi-line input to its first line, silently dropping configure arguments. The replay only matches names that start with a letter or underscore. `self-test.yml` passes multi-line inputs, a flag first, so the fixture fails if a line goes missing, but its pull-request runs are Linux-only: give a change to the replay a manual `Self Test` run on its branch before it merges.
- `ctest` gets `-C <config>` (multi-config generators register no tests without it) and `--no-tests=error`.
- Configure arguments arrive one per line; a line may hold a CMake list (`17;20;latest`), which is escaped so it stays one argument.
- `LucenaGoogleTest` keeps `INSTALL_GTEST` off, clears `INTERFACE_COMPILE_FEATURES` on GoogleTest’s targets for MSVC-style front ends, and pins its default version. Its header explains each; don’t undo them.
- `check-format` installs the clang-format that Lucena’s `.clang-format` (Styleguides) is written for; its output changes between versions, so update them together.
- `LucenaFlagDefaults` must be included before `project()`, so projects fetch these modules before it too: nothing the bootstrap runs may need a compiler. It leaves a caller’s own `CMAKE_USER_MAKE_RULES_OVERRIDE*` and subprojects alone.
- `LucenaTargetDefaults` follows the maintainer’s shared Xcode configuration files (not in any repository here); when those change, update its lists. Its header says what is deliberately not carried over. Each setting reaches the compiler once: as `XCODE_ATTRIBUTE_*` under Xcode, as an option elsewhere. Give a packaged static library `NO_LTO`.
- `LucenaProject`’s `MSVC_LATEST` leaves `CMAKE_CXX_STANDARD` unset for MSVC-style front ends when a target supplies `/std:c++latest`. A CMake without the requested mode would otherwise add an older `/std:` flag, which `/std:c++latest` then overrides with warning D9025. Test-build options must key on `CMAKE_CXX_COMPILER_FRONTEND_VARIANT`, not the compiler ID, because clang-cl reports `Clang` but takes MSVC-style options.
- A header-only package must be the same for every platform: never export anything platform- or compiler-specific except as a generator expression. `lucena_target_platform` runs in the consumer’s configure through the package’s config file.

## Verifying changes

- `tests/run-tests.sh --fixture` locally; extend it when a script gains a mode or an error. It includes `tests/run-matrix-steps.py`, which runs `cmake-matrix.yml`’s own `cmake -P` steps on the fixture as a Linux entry would and fails on any CMake warning, so use `--fixture` after any change to those steps. The workflow-step tests need Python with PyYAML; without it they’re skipped and the run still passes, so check the output for `skipped:`.
- Lint too, since `run-tests.sh` doesn’t and CI fails on any finding: `actionlint`, and `git ls-files -z --cached --others --exclude-standard '*.sh' | xargs -0 -r shellcheck --severity=style` (which includes new, untracked scripts). Silence a finding only with a targeted `# shellcheck disable=SCxxxx` and a comment saying why.
- Workflows can’t run locally. Test a workflow’s bash step with `tests/run-step.py` and an action’s script with stubs, both from `run-tests.sh` (see its `bump-version.yml` and `version-commit.sh` tests), and say what still needs a GitHub run.
- Check settings scripts with `--dry-run` and a stub `gh` on `PATH`.
