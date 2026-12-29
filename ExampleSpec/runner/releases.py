# Created by Ahmed Ragab
"""The reports of release checks, which stay on this Mac in sanity-runs/releases/<version>/. The next
runs compare themselves with the last one."""

import json
import shutil

from devices import REPO

RELEASES = REPO / "sanity-runs" / "releases"


def keep(folder, version, platform, step, releases=RELEASES):
    """Copies the report of one step of a release check."""
    target = releases / version / f"{platform}-{step}"
    shutil.rmtree(target, ignore_errors=True)
    shutil.copytree(folder, target)
    return target


def last(platform, releases=RELEASES):
    """How the cases of the last release ended, or None before the first one."""
    reports = {}
    for file in releases.glob(f"*/{platform}-*/report.json"):
        reports.setdefault(file.parent.parent, []).append(file)
    if not reports:
        return None
    newest = max(reports.values(), key=lambda files: max(file.stat().st_mtime for file in files))
    cases = [case for file in newest for case in json.loads(file.read_text())["cases"]]
    return {(case["part"], case["id"]): case["outcome"] for case in cases}
