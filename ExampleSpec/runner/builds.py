# Created by Ahmed Ragab
"""Builds the app, for debugging or as for a release, with the SDK in this repository or a published one."""

import shutil
import subprocess
import tempfile
from contextlib import contextmanager
from pathlib import Path

LOCAL = "local"
PUBLIC_REPO = "https://github.com/portal-hq/PortalSwift.git"
# What a copy of the app doesn't need.
LEFT_OUT = shutil.ignore_patterns("build", "xcuserdata", "__pycache__", "test-users.local.*")


class BuildError(Exception):
    pass


def ios(repo, simulator, configuration, sdk):
    """The app for a simulator. It is signed, because without entitlements the Keychain and passkeys
    don't work."""
    products = repo / "SPM Example" / "build"
    if sdk != LOCAL:
        products = products / f"sdk-{sdk}"
        with published(repo, sdk) as copy:
            _xcodebuild(copy, simulator, configuration, products)
    else:
        _xcodebuild(repo, simulator, configuration, products)
    return products / "Build" / "Products" / f"{configuration.capitalize()}-iphonesimulator" / "Portal Example.app"


@contextmanager
def published(repo, version):
    """The released SDK with this app in it, in a folder that goes away again. For the Swift Package
    Manager a published package is the repository at its tag, so the project file needs no change."""
    with tempfile.TemporaryDirectory() as folder:
        copy = Path(folder) / "PortalSwift"
        _run(["git", "clone", "--quiet", "--depth", "1", "--branch", version, PUBLIC_REPO, str(copy)], f"There is no release {version}")
        for name in ("SPM Example", "ExampleSpec"):
            shutil.rmtree(copy / name, ignore_errors=True)
            shutil.copytree(repo / name, copy / name, ignore=LEFT_OUT)
        yield copy


def _xcodebuild(repo, simulator, configuration, products):
    command = [
        "xcodebuild", "build", "-quiet", "-project", str(repo / "SPM Example" / "SPM Example.xcodeproj"), "-scheme", "Portal Example",
        "-configuration", configuration.capitalize(), "-destination", f"id={simulator}", "-derivedDataPath", str(products),
        "-onlyUsePackageVersionsFromResolvedFile",
    ]
    _run(command, "The build failed")


def android(repo, configuration, sdk):
    command = [str(repo / "gradlew"), "-q", f":example:assemble{configuration.capitalize()}"]
    if sdk != LOCAL:
        command.append(f"-PpublishedSdk={sdk}")
    _run(command, "The build failed", folder=repo)
    return repo / f"example/build/outputs/apk/{configuration}/example-{configuration}.apk"


def _run(command, problem, folder=None):
    result = subprocess.run(command, cwd=folder, stdin=subprocess.DEVNULL, capture_output=True, text=True)
    if result.returncode:
        # Only the errors: a full build log also has the values of the files with the keys.
        lines = result.stdout.splitlines() + result.stderr.splitlines()
        errors = [line for line in lines if "error:" in line or line.startswith(("e: ", "fatal:"))]
        raise BuildError("\n".join([f"{problem}:", *errors[:20]]))
