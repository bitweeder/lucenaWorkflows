[![Actions Status](https://github.com/bitweeder/lucenaWorkflows/actions/workflows/self-test.yml/badge.svg?branch=main)](https://github.com/bitweeder/lucenaWorkflows/actions/workflows/self-test.yml)

# lucenaWorkflows

Shared CI, release automation and CMake modules for Lucena projects, extracted from [lucenaBAL](https://github.com/bitweeder/lucenaBAL). Projects call the reusable workflows and composite actions by version (`@v3`) and fetch the CMake modules at the same version, so a fix here reaches every project when it moves to the new version.

New projects start from the Copier template [lucenaRepoT](https://github.com/bitweeder/lucenaRepoT), which writes the thin per-repository files (caller workflows, `CMakeLists.txt`, version file, settings script) that point here. Existing projects can adopt it the same way (see its README), or wire up the pieces below by hand.

These GitHub modules are Claude-generated. The package is still being evaluated, and is very likely not ready for general use.

## What’s here

### Reusable workflows (`.github/workflows/`)

| Workflow | Does | Caller grants |
|---|---|---|
| `cmake-matrix.yml` | Configures, builds and tests a CMake project on macOS (Xcode), Ubuntu (GCC), Windows (MSVC) and Windows (clang-cl), each with the newest released toolchain on the newest runner image. Optionally builds extra targets, checks the formatting (`check-format`, on Linux with a pinned clang-format), checks that configuring leaves tracked files alone, checks a release tag against the project’s version, and packs and checks packages. | `contents: read` |
| `changes.yml` | Decides whether a push changes anything but documentation (`.github/docs-only.txt`), and defers a merge that `bump-version.yml` will bump to the bump commit. With `reuse-main-run`, a tag whose commit already passed on the main branch isn’t tested again. With `branch-workflow`, neither is an unreleased merge, or its version bump, whose files already passed on the pull request’s branch. With `skip-private-tests`, a private repository skips the expensive jobs unless the run was started by hand. Outputs `code`, `tests`, `deferred` and `tested-run`. | `contents: read`, `pull-requests: read`; `actions: read` with `reuse-main-run` or `branch-workflow` |
| `lint.yml` | Lints the caller’s workflows with actionlint and its tracked `*.sh` files with shellcheck (which reads its `.shellcheckrc`). Every finding fails by default; `shellcheck-severity` lowers the bar. `hadolint: true` also checks its tracked Dockerfiles with hadolint (which reads its `.hadolint.yaml`). | `contents: read` |
| `bump-version.yml` | On a push to the main branch that merged a pull request (or by hand), bumps the version by the pull request’s label (`version:major`, `version:minor`, `version:patch`, `version:none`) or, without one, by `default-bump` (patch), regenerates the files that carry it, and pushes, as a GitHub App. Unlabeled docs-only merges aren’t bumped. With `tag-labeled`, a label also asks for a release; with `tag-bumps`, every bump does. | `contents: read`, `pull-requests: read` |
| `tag-merge.yml` | The last job of a main-branch run: tags the commit it tested, if a label or `tag-release.yml` asked for a release, as a GitHub App. Also handles repositories that keep their version only in tags, where `default-bump` (none) says what an unlabeled pull request releases. See [Releases](#releases). | `contents: read`, `pull-requests: read` |
| `tag-release.yml` | Run by hand: sets the version (or keeps it), commits, and tags `v<version>`, as a GitHub App, which starts the caller’s tag CI. With `tag-after-ci`, a new version commit is tagged by `tag-merge.yml` instead. | nothing |
| `draft-release.yml` | On a tag, creates a draft release with generated notes and the `package-*` artifacts of this run or, with `run-id`, of the one that tested the commit. | `contents: write`; `actions: read` with `run-id` |
| `doxygen-pages.yml` | Builds Doxygen docs with a pinned Doxygen and publishes them to GitHub Pages; when the repository is private (unless `private-pages`) or has no Pages site, only uploads them as an artifact. | `contents: read`, `pages: write`, `id-token: write` |
| `visibility-changed.yml` | Called `on: public`: when the repository is made public, opens an issue saying to apply its settings again (see [Changing visibility](#changing-visibility)). | `issues: write` |

Each file’s header documents its inputs and shows a caller. A workflow can’t hold more permissions than its caller grants, so callers grant at least the column above.

### Releases

A version tag never exists before its commit passes on the main branch, and the tests don’t run twice:
1. A pull request labeled `version:major`, `version:minor` or `version:patch` merges. `bump-version.yml` commits the new version with a `Release-Version: X.Y.Z` line. (`tag-release.yml` makes the same kind of commit by hand.)
2. The caller’s main-branch run tests that commit and builds the packages.
3. If it passes, `tag-merge.yml` tags the commit. If it doesn’t, there’s no tag: fix it with another labeled pull request, which gets the next version.
4. The tag’s own run finds the passing one, skips the tests, and drafts the release from its packages. The maintainer reviews and publishes it.

If a merge changes workflow files while step 2 is running, GitHub can refuse the tag in step 3, since the App has no Workflows permission. The job then prints the commands to tag the commit by hand.

A tag pushed by hand joins at step 4; if no passing run is found, or its packages have expired, the tests run first. In a private repository with `skip-private-tests`, steps 2 and 4 don’t test or build anything, so the tag marks an untested commit and the draft has no packages; run the caller on the tag by hand to add them. A tag that isn’t on the main branch, or doesn’t match the version file, fails and drafts nothing.

### Composite actions (`actions/`)

- `ci-result`: the body of the `CI Result` job, the one check to require. It passes when every needed job succeeded or was skipped as docs-only, and fails otherwise. The job itself has to be in the caller, since it must `need` the caller’s jobs.
- `docs-only`: classifies a range of commits (used by `changes.yml` and `bump-version.yml`).
- `merged-pr`: finds the pull request a push to the main branch merged, through the API (used by `changes.yml` and `bump-version.yml`, so they agree).
- `tested-branch`: finds the run that already tested a merge’s files on the pull request’s branch (used by `changes.yml`).
- `tested-run`: checks a release tag, and finds the main-branch run that already tested its commit (used by `changes.yml`).
- `version-commit`: bumps or sets the version, commits, optionally tags or marks it for release, and pushes, as the App’s bot (used by `bump-version.yml` and `tag-release.yml`).
- `select-toolchain`: picks the newest released compiler on the runner (used by `cmake-matrix.yml` and `doxygen-pages.yml`).

### CMake modules (`cmake/`)

| Module | Provides |
|---|---|
| `LucenaProject` | Rejects in-source builds; `lucena_project_defaults()` (C++ standard, extensions off, hidden visibility, module scanning off) and `LUCENA_MSVC_FRONTEND`. `lucena_target_cxx_standard()`: builds a target, and its users, as the C++ version chosen with `CMAKE_CXX_STANDARD`, or for the Lucena projects alone with `LUCENA_CXX_STANDARD`, on every compiler. |
| `LucenaFlagDefaults` | Included before `project()`: Lucena’s optimization levels (`-Os` for Release, `-Oz` for MinSizeRel) in place of CMake’s, through `LucenaFlagOverrides`. |
| `LucenaTargetDefaults` | `lucena_target_defaults()`: the settings of Lucena’s shared Xcode configuration files (warnings, Standard Library hardening, LTO, dead stripping) for one target, on every platform and with every generator. `LUCENA_BASE_OPTIONS`: the base warnings and MSVC conformance options to give each target with them. |
| `LucenaVersion` | `lucena_generate_files()`: writes version-carrying files (e.g. a version header) into the source tree from templates; `lucena_version_string()`. |
| `LucenaSetVersion` | A `cmake -P` script that shows, bumps or sets the version in a `.cmake` or plain `VERSION` file and regenerates those files. |
| `LucenaFormat` | `lucena_add_format_targets()`: `format` and `format-dry` with clang-format, for the top-level project only. |
| `LucenaIdeSources` | `lucena_add_ide_sources()`: lists the project’s files, headers and docs included, in a generated Xcode project’s navigator. |
| `LucenaGoogleTest` | `lucena_fetch_googletest()`: GoogleTest set up so it never reaches the package, and so MSVC-style front ends don’t get two `/std:` flags; `LUCENA_GOOGLETEST_REPOSITORY` fetches it from a mirror. `lucena_discover_tests()`: `gtest_discover_tests` with a time limit that suits slow Windows runners. |
| `LucenaGitUrl` | `lucena_git_url()`: the URL to fetch a dependency from. With `LUCENA_GIT_SSH` on, as a CMake or environment variable, GitHub’s HTTPS URLs become SSH ones, for private repositories. |
| `LucenaGitRef` | `lucena_git_ref()`: the tag to fetch a dependency at. Given a minor version, `vX.Y`, it’s the newest `vX.Y.Z`, looked up at each configure, so patch releases need no change in the projects that use them; an exact tag or a commit is used as it is. |
| `LucenaPackage` | `lucena_install_package()`: install rules, CMake package files and CPack for header-only libraries, compiled libraries and applications. |
| `LucenaInstallTest` | `lucena_add_install_test()`: installs the build tree, checks nothing strays outside the package’s directories, and builds a `find_package` consumer against it. |
| `LucenaTargetPlatform` | `lucena_target_platform()`: `<PREFIX>_TARGET_OS_*` and `<PREFIX>_PACKAGING_API` definitions, applied in the consumer’s configure for platform-independent packages. `-DLUCENA_TARGET_PLATFORM=EMPTY` selects the placeholder Empty platform on any system. |

Each module’s header documents its functions. A project fetches them like this (lucenaRepoT writes it as `cmake/LucenaBootstrap.cmake`):

```cmake
include (FetchContent)
FetchContent_Declare (
	lucenaWorkflows
	GIT_REPOSITORY https://github.com/bitweeder/lucenaWorkflows.git
	GIT_TAG v3
	GIT_SHALLOW TRUE
)
FetchContent_MakeAvailable (lucenaWorkflows)
list (APPEND CMAKE_MODULE_PATH "${lucenaworkflows_SOURCE_DIR}/cmake")
```

Do this before `project()` if the project uses `LucenaFlagDefaults`, which only works there; the other modules are included after it.

This repository has no top-level `CMakeLists.txt`, so `FetchContent_MakeAvailable` only downloads it. To work offline or against a local checkout, configure with `-DFETCHCONTENT_SOURCE_DIR_LUCENAWORKFLOWS=/path/to/lucenaWorkflows`. A package that uses `PLATFORM_PREFIX` installs its own copy of `LucenaTargetPlatform.cmake`, so its consumers never need this repository.

### Settings (`tools/settings/`)

Branch rulesets, labels, Pages, variables and secrets aren’t files, so `apply-settings.sh` applies them with `gh`. Run it by hand from the repository’s directory as an administrator; `--dry-run` prints every call first, and running it again is harmless. A typical run:

```sh
tools/settings/apply-settings.sh --app-slug <release-app> --pages \
	--env-secret RELEASE_APP_CLIENT_ID=<client-id> \
	--env-secret RELEASE_APP_PRIVATE_KEY=@<app>.private-key.pem
```

It creates the `version:*` labels, the `release` environment, and four rulesets. Each rule is in one ruleset only, and there’s one ruleset per bypass list, so they never overlap:

| Ruleset | Applies to | Rules | Release App bypasses | Admins bypass |
|---|---|---|---|---|
| **Pull Requests Only** | default branch | no updates | yes¹ | only to merge a pull request |
| **Merge Hygiene** | default branch | `CI Result` passed, signed commits | yes¹ | no |
| **No force pushes or deletions** | default branch | as named | no | no |
| **Release Tags** | `v*` tags | no creation, moves or deletion | yes | yes |

¹ Not with `--app-tags-only`, for a repository where the App pushes only tags, as here and in lucenaRepoT.

- **Nobody pushes to the default branch**, and only an admin merges into it, by confirming GitHub’s “bypass rules” prompt on the pull request. No approval is required on top: it would stop nobody else, and it only proves that someone’s token gave it. The App is the exception, because its bump and release commits are pushed directly and unsigned.
- **`CI Result` binds admins too.** It’s accepted only from GitHub Actions, and isn’t required to be up to date with the branch, because every merge is followed by a version bump commit, which would otherwise make every other open pull request stale. If it can’t report, because GitHub Actions is down for example, disable **Merge Hygiene** in Settings → Rules for as long as it takes.
- **Every commit in a pull request must be signed**, even though it’s squashed: GitHub checks the branch’s own commits.
- **Whoever pushes branches needs an account without the admin role.** That goes for an agent too: an admin’s SSH key can push release tags, and an admin’s token with Contents: write can merge.

Options adjust it (`--check`, `--no-checks`, `--no-signatures`, `--no-tag-creation`, `--no-app`), and each ruleset is updated in place. A repository without CI needs `--no-checks`, or nothing can ever merge.

**Where a secret goes** depends on what it can do:
- **Repository secrets** (`--secret`) are for build and test: low-privilege or read-only tokens that must work on every branch. A workflow pushed to any branch can read them.
- **Environment secrets** (`--env-secret`) are for anything that can change something, such as the release App’s credentials. They go in the `release` environment, which only the default branch’s runs can use. `bump-version.yml`, `tag-merge.yml` and `tag-release.yml` run in it. The script deletes a repository secret of the same name, since any branch could still read that copy.

It also sets the repository settings every Lucena project shares (since v2), each of which an option turns off:
- head branches are deleted once merged (`--no-delete-branch-on-merge`)
- only squash merges are allowed, with the pull request’s title as the message (`--all-merge-methods`; since v3). GitHub can’t sign a rebase merge, and one commit per pull request keeps each merge, its version and its revert together. Start new work from the updated main branch, not from a squashed one.
- no wiki or Projects (`--wiki`, `--projects`)
- Dependabot alerts and security updates, and secret scanning with push protection (`--no-security`)
- `GITHUB_TOKEN` is read-only by default, and Actions can’t approve pull requests (`--no-workflow-permissions`). Every workflow here, and every caller lucenaRepoT writes, states the permissions it needs.

`--description` and `--homepage` set the repository’s About box (`--pages-homepage` uses the Pages URL while the site is published), and `--vulnerability-reporting` turns on private vulnerability reporting.

#### Public and private repositories

GitHub offers less to a private repository, and how much less depends on the owner’s plan. The script reads both (the plan from `gh api user` or `gh api orgs/<owner>`; `unknown` if it can’t see it) and applies only what’s offered, saying what it skips; an `internal` repository counts as private. An unknown plan is treated as paid, with a warning, so a call the plan doesn’t cover fails visibly.

| Setting | Public | Private, Free plan | Private, Pro, Team or Enterprise |
|---|---|---|---|
| Rulesets | yes | skipped: GitHub doesn’t enforce them | yes |
| `release` environment | yes | skipped: its secrets go in the repository, with a warning | yes |
| Pages (`--pages`) | yes | skipped | only with `--private-pages`; the site is **public** all the same |
| Secret scanning, push protection | yes | skipped | personal accounts: skipped; organizations: tried, needs GitHub Secret Protection |
| Private vulnerability reporting | yes | skipped | skipped |
| Labels, Dependabot, branch deletion, wiki and Projects, token permissions, variables, secrets | yes | yes | yes |

A Pages site is public even when its repository isn’t, so a private repository’s docs are published only if both of these ask for it: `--private-pages` here, which creates the site, and `private-pages: true` in the caller of `doxygen-pages.yml`, which deploys to it. Otherwise that workflow only uploads them as an artifact. Private sites need an organization on GitHub Enterprise Cloud.

A private lucenaWorkflows also has to let the owner’s other repositories use its workflows (Settings → Actions → Access); see below.

#### Changing visibility

Run the settings script again after making a repository public or private; it converges either way:
- **Private → public:** it adds whatever the new visibility allows: the rulesets and the `release` environment (on Free; pass its secrets again with `--env-secret`), Pages, secret scanning with push protection, and vulnerability reporting when asked for.
- **Public → private:** it unpublishes the Pages site, whose docs would otherwise stay public (unless `--private-pages`), and clears a `--pages-homepage` website. GitHub turns off secret scanning and vulnerability reporting by itself, and on Free stops enforcing the rulesets, which it keeps.

`--visibility public|private` makes the change and applies the rest in one run, e.g. `tools/settings/apply.sh --visibility public`. It asks first (`--yes` skips the question): going public publishes the whole history, and going private loses the repository’s stars and watchers. A dry run prints the change and plans the rest as if it were made.

GitHub fires a `public` event when a repository is made public, so a caller of `visibility-changed.yml` opens an issue saying to run the settings script. Nothing fires when a repository is made private. Neither direction applies settings automatically: a workflow would need a GitHub App with Administration: write, far more than the release App (Contents only) should hold.

These steps stay manual:
- **The release App.** Create a GitHub App with Repository permissions → Contents: Read and write, and no webhook. Install it on each repository, or once on all of them, and store its client ID and a private key in each repository’s `release` environment (`--env-secret`). Personal accounts have no organization secrets, so callers pass them to `bump-version.yml`, `tag-release.yml` and `tag-merge.yml` explicitly. `secrets: inherit` only works within an organization.
- **Classic branch protection.** Remove any from the default branch (Settings → Branches). GitHub enforces it along with the rulesets, whose bypass lists don’t apply to it, so it can block the App’s version bumps. The script warns if it finds any.
- **Actions access.** While this repository is private, other repositories can use its workflows only if its Settings → Actions → Access allows repositories owned by the user. `tools/settings/self.sh` sets that.
- **No SHA-pinning requirement.** Leave “Require actions to be pinned to a full-length commit SHA” off in Settings → Actions → General, here and in every repository that calls these workflows. The reusable workflows call this repository’s actions at `v3`, and a commit can’t pin itself to its own SHA. The policy is enforced in the repository where the run happens, which for a caller’s run is the caller’s. Every third-party action is pinned to a SHA by convention instead.

## Versioning

Releases are tagged `vX.Y.Z`, and the major tag `vX` that consumers pin moves with them. Merging a pull request does both once `Self Test` passes on `main`: it releases a minor version if the pull request is labeled `version:minor`, nothing if it’s labeled `version:none`, and otherwise a patch version, even for a change to documentation alone. `tools/release.sh` does the same by hand. Either way, `release.yml` drafts the release. `version:major` is refused, since a new major tag is set up by hand (below). Inside a major version, a caller never needs to change: inputs are only added, with defaults that keep the old behaviour. Anything else starts a new major version.

The reusable workflows call this repository’s actions at `@v3`, because a reusable workflow can’t name the ref it was called at. So the major tag must exist before any workflow here can run, `Self Test` included, and a pull request can’t merge until `Self Test` passes. To start a new major version, say `v4`:
1. On a branch, change every `@v3` reference, and open a pull request labeled `version:none`. **Without that label, merging it releases a `v3` patch and moves `v3` to the breaking change.**
2. Tag the branch’s head `v4` and push only that tag (`git push origin refs/tags/v4`), then run `Self Test` again. If the branch changes, move the tag with it. Nobody uses `v4` yet, and it doesn’t match `release.yml`, so nothing is released.
3. Once it passes, merge, and run `tools/release.sh 4.0.0` from the updated `main`, which moves `v4` there.

A new repository has no rulesets yet, so push `main`, run `tools/release.sh`, rerun `Self Test`, and apply the settings last.

**v2 → v3:** stricter settings, and the App’s credentials move to an environment. No workflow input changed. For each repository:
1. Change `@v2` to `@v3` in its workflows and its bootstrap’s `GIT_TAG`, and merge that. A project made from lucenaRepoT runs `tools/copier-update.sh --data workflows_ref=v3`.
2. Only then run its settings script, with `--env-secret` for both of the App’s secrets. v2’s workflows can’t read the environment, so moving the secrets first stops releases. Until they’re moved, v3’s workflows use the repository’s.

`--approvals`, `--no-pull-request` and `--admin-bypass` are gone, since nothing is left for them to adjust. Don’t run v2’s settings script on a repository again: it would let admins bypass **Merge Hygiene**.

**v1 → v2:** `apply-settings.sh` now applies the shared repository settings above by default; v1 changed them only when asked. Nothing else changed. To move, a caller changes `@v1` to `@v2` in its workflows and `GIT_TAG v1` to `GIT_TAG v2` (or its bootstrap’s equivalent), and its settings script’s default ref; projects made from lucenaRepoT get all of that from `copier update`. `v1` stays where it is.

## Developing

```sh
tests/run-tests.sh            # the CMake scripts and the actions' scripts, offline
tests/run-tests.sh --fixture  # plus tests/fixture, as a header-only and a compiled library
```

`Self Test` (`.github/workflows/self-test.yml`) runs both, lints the workflows (actionlint) and scripts (shellcheck), and runs `cmake-matrix.yml` on the fixture: on Ubuntu/GCC alone for a pull request, and on every platform for a push to `main` or a manual run. Its `Self Test Result` check is the one to require.

## License

[University of Illinois/NCSA Open Source License](LICENSE.md).
