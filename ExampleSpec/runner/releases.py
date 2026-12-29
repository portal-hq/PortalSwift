# Created by Ahmed Ragab
"""The reports of release checks, which stay on this Mac in sanity-runs/releases/<version>/. The next
runs compare themselves with the last one."""

import json
import shutil

from devices import REPO

RELEASES = REPO / "sanity-runs" / "releases"


def folder(options):
    """Where a check is kept. A rehearsal isn't a release, so nothing compares itself with it."""
    is_release = (options.environment, options.build) == ("production", "release")
    return RELEASES if is_release else RELEASES.with_name("rehearsals")


def keep(folder, version, platform, step, releases=RELEASES):
    """Copies the report of one step of a release check."""
    target = releases / version / f"{platform}-{step}"
    shutil.rmtree(target, ignore_errors=True)
    shutil.copytree(folder, target)
    return target


def version_of(cases):
    """The version of the SDK that the app was built with, or None if no use case ran."""
    return next((case.record["config"]["build"]["sdkVersion"] for case in cases if case.record), None)


def last(platform, releases=RELEASES, besides=None):
    """How the cases of the last release ended, or None before the first one. `besides` is the version
    that is tested now, whose first reports may be there already."""
    reports = {}
    for file in releases.glob(f"*/{platform}-*/report.json"):
        if file.parent.parent.name != besides:
            reports.setdefault(file.parent.parent, []).append(file)
    if not reports:
        return None
    newest = max(reports.values(), key=lambda files: max(file.stat().st_mtime for file in files))
    cases = [case for file in newest for case in json.loads(file.read_text())["cases"]]
    return {(case["part"], case["id"]): case["outcome"] for case in cases}
