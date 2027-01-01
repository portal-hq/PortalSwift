# Created by Ahmed Ragab
"""Runs Maestro flows and reads what it says about each one."""

import os
import re
import shutil
import subprocess
from pathlib import Path

# [Failed] signing.personalSign (20s) (Assertion is false: id: … is visible)
# A round minute has no seconds: (1m).
RESULT = re.compile(r"^\[(Passed|Failed)\] (.+?) \((?:\d+[hms] ?)+\)(?: \((.*)\))?\s*$")

HIDDEN = "••••••••"


class MaestroError(Exception):
    pass


def command():
    installed = shutil.which("maestro") or str(Path.home() / ".maestro/bin/maestro")
    if not Path(installed).exists():
        raise MaestroError("Maestro isn't installed. See https://docs.maestro.dev")
    return installed


def result(line):
    """The name of the flow and its error from one line of output, or `None`."""
    match = RESULT.match(line)
    if not match:
        return None
    outcome, name, error = match.groups()
    return name, None if outcome == "Passed" else error or "The test failed"


def keep_pictures(output, folder):
    """Copies the pictures out of Maestro's output. The rest of it has every typed value in it."""
    folder.mkdir(parents=True, exist_ok=True)
    for picture in output.rglob("*.png"):
        shutil.copy(picture, folder)


def run(device, flows, values, output, needed=None):
    """Runs flows in order on one device. Returns the error of each flow that ran, by its name, with
    `None` for one that passed.

    Everything stops when the flow called `needed` fails, because the others can't work without it."""
    # A suite's report is always one, so a single flow prints the same lines as several.
    arguments = [command(), "--device", device.id, "test", "--no-ansi", "--format", "junit", "--output", str(output / "junit.xml")]
    arguments += ["--test-output-dir", str(output)]
    for name, value in values.items():
        arguments += ["-e", f"{name}={value}"]
    environment = {**os.environ, "MAESTRO_CLI_NO_ANALYTICS": "1"}
    process = subprocess.Popen(
        arguments + [str(flow) for flow in flows], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=environment
    )
    errors, lines = {}, []
    with process:
        for line in process.stdout:
            lines.append(line)
            found = result(line)
            if found:
                name, error = found
                errors[name] = error
                print(f"  {'✗' if error else '✓'} {name}", flush=True)
                if error and name == needed:
                    process.terminate()
    if not errors:
        raise MaestroError("Maestro ran no flow:\n" + without_names("".join(lines[-15:]), values))
    return {name: error and without_names(error, values) for name, error in errors.items()}


def screen(device):
    """Everything on the screen, as Maestro sees it."""
    environment = {**os.environ, "MAESTRO_CLI_NO_ANALYTICS": "1"}
    return subprocess.run([command(), "--device", device.id, "hierarchy"], capture_output=True, text=True, env=environment).stdout


def without_names(text, values):
    """The name of a long-lived user is as private as its password, and so is an email address."""
    for name in ("PASSWORD", "USERNAME", "EMAIL"):
        if values.get(name):
            text = text.replace(values[name], HIDDEN)
    return text
