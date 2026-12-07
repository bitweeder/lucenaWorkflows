#!/usr/bin/env python3
#
# Lucena Workflows
# “tests/run-step.py”
# Copyright © 2026 Lucena
# All Rights Reserved
#
# This file is distributed under the University of Illinois Open Source
# License. See LICENSE.md for details.
#
# Usage: run-step.py <workflow> <job> <step name>
#
# Runs one `shell: bash` step of a workflow on this machine, as GitHub would
# (`bash --noprofile --norc -eo pipefail`), so `tests/run-tests.sh` can test a
# step's logic where it lives. The step's `env:` block isn't evaluated: the
# caller sets those variables in the environment instead. Its outputs are
# written to a scratch `GITHUB_OUTPUT` and printed after its own output,
# each as `output: <name>=<value>`. Exits with the step's status.

import os
import subprocess
import sys
import tempfile

import yaml


def main(workflow, job, name):
    with open(workflow, encoding="utf-8") as f:
        steps = yaml.safe_load(f)["jobs"][job]["steps"]

    step = next(s for s in steps if s.get("name") == name)

    if step.get("shell") != "bash":
        print(f"{name} isn't a bash step")
        return 2

    with tempfile.TemporaryDirectory() as scratch:
        script = os.path.join(scratch, "step.sh")
        outputs = os.path.join(scratch, "output")

        with open(script, "w", encoding="utf-8") as f:
            f.write(step["run"])

        open(outputs, "w").close()
        env = dict(os.environ, GITHUB_OUTPUT=outputs)
        result = subprocess.run(["bash", "--noprofile", "--norc", "-eo", "pipefail", script], env=env)

        with open(outputs, encoding="utf-8") as f:
            for line in f:
                print("output: " + line.rstrip("\n"))

    return result.returncode


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
