# AGENTS.md

This file provides guidance to coding agents when working with code in this repository.

## What this is

Shared GitHub workflows, composite actions, CMake modules and settings scripts for Lucena projects; `README.md` describes each piece and how projects use it. Projects pin a major tag (`@v2`), so everything here is a public interface: inside a major version, only add inputs, options and outputs, with defaults that keep the old behaviour. Anything else needs a new major version (see Versioning in `README.md`). lucenaBAL is the reference consumer, and the Copier template lucenaRepoT writes the callers for new projects; a change here usually needs matching changes there.

## Layout and conventions

- `.github/workflows/`: the reusable workflows (`on: workflow_call`), plus `self-test.yml`, this repository’s own CI. Each file’s header documents its inputs and shows a caller; keep it current.
- `actions/<name>/`: composite actions. Scripts the workflows need live beside an action and are reached through `GITHUB_ACTION_PATH`, because a reusable workflow’s checkout is the caller’s repository, not this one. Workflows refer to the actions as `bitweeder/lucenaWorkflows/actions/<name>@v2`; a reusable workflow can’t name its own ref, so they run the actions as `v2` has them. That’s also why neither this repository nor any caller can require SHA-pinned actions in its Actions settings (the policy applies to the repository where the run happens, nested actions included); pin every third-party action by hand instead.
- `cmake/`: modules (`include (LucenaX)`) and `cmake -P` scripts (`LucenaSetVersion.cmake`, `LucenaFormatRun.cmake`, `LucenaInstallTestRun.cmake`). Functions are `lucena_*` and variables `LUCENA_*`. There’s deliberately no top-level `CMakeLists.txt`, so `FetchContent_MakeAvailable` only downloads the repository.
- `tools/settings/apply-settings.sh` applies the GitHub settings the workflows expect (labels, rulesets, Pages, variables, secrets) with `gh`. Settings changes are always scripts the maintainer runs by hand, never applied from an agent session. `self.sh` holds this repository’s own settings, and `tools/release.sh` tags releases.
- `tests/run-tests.sh` tests the scripts offline; `tests/fixture/` is a small project that uses every module.
- Actions are pinned to full commit SHAs, with the tag in a comment; update both together. Dependabot watches them.
- Never make a git commit on your own: leave every change uncommitted for the maintainer to review.
- License: University of Illinois/NCSA. Keep the existing file header blocks.

## Behaviour that callers depend on

These came out of lucenaBAL’s CI and were confirmed there; keep them when changing the code:
- `CI Result` (`actions/ci-result`) is the only check a ruleset should require. A skipped matrix never reports its per-entry checks, so requiring those makes GitHub wait forever.
- `changes.yml` compares a branch with its merge base on the main branch, not just its latest push, because the head commit’s checks stand for the whole branch. On the main branch it compares with `github.event.before`, and it defers a merge that `bump-version.yml` will bump. The bump commit’s run would cancel the merge commit’s anyway, marking it failed. Any doubt runs the tests.
- `bump-version.yml` runs on pushes to the main branch, not on `pull_request_target`. GitHub blocks that trigger on public repositories unless an Actions policy allows it (since December 2026), and it runs with write access even for pull requests from forks. `actions/merged-pr` finds the pull request a push merged through the API, with retries, since the association can lag the push. A push by a bot (the App’s bump and release commits) or one that merged nothing (a direct push) isn’t bumped. `changes.yml` uses the same action for its deferral, so the two agree. `pull_request_target` callers still work; either way, check out only the main branch, and read nothing from the pull request but its number and labels.
- Pushes made with `GITHUB_TOKEN` start no workflows, so the bump and tag pushes use a GitHub App token, whose pushes do. Classic branch protection can’t let an App bypass required checks; rulesets can.
- `version-commit.sh` restarts from the remote branch when a push is rejected, rather than rebasing over version lines. It refuses changes beyond the files `LucenaSetVersion.cmake` reports. It also pushes the commit before the tag, so a tag never points at a commit the branch lacks.
- `cmake-matrix.yml`’s Windows entries use Ninja inside the Visual Studio environment. Under the Visual Studio generator, every configure-time compile is a separate MSBuild build, which made lucenaBAL’s configure several times slower. Configure saves that environment to `environment_script_output.txt`, and every later step that compiles or runs `ctest` replays it, including any step that builds a consumer. clang-cl comes from Visual Studio’s `VC/Tools/Llvm/x64/bin`, which the environment doesn’t put on `PATH`.
- On Windows, the replay resets every variable in the dump, the step’s own `env:` inputs included, and `set` prints a multi-line value as several lines, so an input read after the replay is cut to its first line. That once dropped all but the first of lucenaBAL’s configure arguments, silently skipping its false-negative tests on Windows. Every step reads its inputs into CMake variables before the replay, and the replay only matches names that start with a letter or underscore. `self-test.yml` passes multi-line inputs, a flag first, so the fixture fails if a line goes missing. Its pull-request runs are Linux-only, so that guard reaches Windows only on `main` and manual runs: give a change to the replay a manual `Self Test` run on its branch before it merges.
- `ctest` gets `-C <config>` (multi-config generators register no tests without it) and `--no-tests=error`.
- Configure arguments arrive one per line; a line may hold a CMake list (`17;20;latest`), which is escaped so it stays one argument.
- `LucenaGoogleTest` turns off `INSTALL_GTEST`, so GoogleTest never reaches a package. For MSVC-style front ends, it also clears the `INTERFACE_COMPILE_FEATURES` on GoogleTest’s targets, so a test target doesn’t get both `/std:c++17` and `/std:c++latest` (D9025). GoogleTest’s own CMake gives MSVC-style compilers `-W4 -WX`, so a new compiler warning in its sources fails the build; that’s why the default version is pinned.
- `LucenaProject`’s `MSVC_LATEST` leaves `CMAKE_CXX_STANDARD` unset for MSVC-style front ends when a target supplies `/std:c++latest`. A CMake without the requested mode would otherwise add an older `/std:` flag, which `/std:c++latest` then overrides with warning D9025. Test-build options must key on `CMAKE_CXX_COMPILER_FRONTEND_VARIANT`, not the compiler ID, because clang-cl reports `Clang` but takes MSVC-style options.
- A header-only package must be the same for every platform: never export anything platform- or compiler-specific except as a generator expression. `lucena_target_platform` runs in the consumer’s configure through the package’s config file.

## Verifying changes

- `tests/run-tests.sh --fixture` locally; extend it when a script gains a mode or an error. It includes `tests/run-matrix-steps.py`, which runs `cmake-matrix.yml`’s own `cmake -P` steps on the fixture as a Linux entry would and fails on any CMake warning; run it after any change to those steps.
- Workflows can’t run locally. Check YAML with a parser, simulate shell steps with stubs (as `run-tests.sh` does for `version-commit.sh` with a local bare remote), and say what still needs a GitHub run.
- Check settings scripts with `--dry-run` and a stub `gh` on `PATH`.
