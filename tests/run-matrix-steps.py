#!/usr/bin/env python3
#
# Lucena Workflows
# “tests/run-matrix-steps.py”
# Copyright © 2026 Lucena
# All Rights Reserved
#
# This file is distributed under the University of Illinois Open Source
# License. See LICENSE.md for details.
#
# Usage: run-matrix-steps.py <workflow> <workspace>
#
# Runs the `cmake -P` steps of `cmake-matrix.yml`'s build job (Configure,
# Build, Test, Extra Targets, Package) on this machine, in <workspace>, a copy
# of this repository, as a Linux entry would on GitHub: the `${{ … }}`
# expressions are replaced with a Linux entry's values, and the inputs are
# the multi-line ones `self-test.yml` passes for `tests/fixture`. It fails on
# any step that fails or prints a CMake warning, so the steps' own logic is
# tested before a push. The Windows-only parts (the Visual Studio
# environment) and the bash steps still need a GitHub run.
#
# `tests/run-tests.sh --fixture` runs it. FETCHCONTENT_SOURCE_DIR_GOOGLETEST,
# when set, is passed on to the configure.

import os
import subprocess
import sys

import yaml

STEPS = ["Configure", "Build", "Test", "Extra Targets", "Package"]

SUBSTITUTIONS = {
    "${{ runner.os }}": "Linux",
    "${{ matrix.config.environment_script }}": "",
    "${{ matrix.config.generator }}": "",
    "${{ matrix.config.compiler }}": "",
    "${{ matrix.config.build_type }}": "Release",
    "${{ matrix.config.id }}": "linux64-gcc-libstdcpp",
}


def main(workflow, workspace):
    with open(workflow, encoding="utf-8") as f:
        steps = {s["name"]: s for s in yaml.safe_load(f)["jobs"]["build"]["steps"] if "name" in s}

    configure_args = ["-DLWF_CHECK_ARGS=ON", "-DLWF_KIND=LIBRARY", "-DLWF_EXPECT_LIST=a;b;c"]

    if os.environ.get("FETCHCONTENT_SOURCE_DIR_GOOGLETEST"):
        configure_args.append("-DFETCHCONTENT_SOURCE_DIR_GOOGLETEST=" + os.environ["FETCHCONTENT_SOURCE_DIR_GOOGLETEST"])

    env = dict(
        os.environ,
        CONFIGURE_ARGS="\n".join(configure_args),
        SOURCE_DIR="tests/fixture",
        PACK="true",
        EXTRA_TARGETS="lwFixture\nlwFixtureTest",
        CONSUMER_DIR="tests/fixture/consumer",
        CONSUMER_EXE="lwFixtureConsumer",
        CONSUMER_ARGS="-DLWF_CHECK_ARGS=ON\n-DLWF_EXPECT_LIST=x;y",
    )

    for name in STEPS:
        script = steps[name]["run"]

        for expression, value in SUBSTITUTIONS.items():
            script = script.replace(expression, value)

        if "${{" in script:
            print(f"FAILED: {name}: unhandled expression {script[script.index('${{'):][:60]}")
            return 1

        path = os.path.join(workspace, f"step-{name.replace(' ', '-')}.cmake")

        with open(path, "w", encoding="utf-8") as f:
            f.write(script)

        result = subprocess.run(["cmake", "-P", path], cwd=workspace, env=env, capture_output=True, text=True)
        output = result.stdout + result.stderr
        warnings = [line for line in output.splitlines() if "CMake Warning" in line]

        if result.returncode != 0 or warnings:
            print(f"FAILED: step {name}: exit {result.returncode}, {len(warnings)} warning(s)")
            print(output[-3000:])
            return 1

        print(f"ok: step {name}")

    packages = sorted(os.listdir(os.path.join(workspace, "package")))

    if not packages:
        print("FAILED: no packages")
        return 1

    print(f"ok: packages {', '.join(packages)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
