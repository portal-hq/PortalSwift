#!/usr/bin/env python3
# Created by Ahmed Ragab
"""Lists the fields that a result has on one platform only:

    python3 ExampleSpec/runner/compare.py <folder of an iOS run> <folder of an Android run>

It looks at the reads that passed in both runs. Run the same suite on both first, best with the read
user, whose data is the same on both. A field can also be missing because it was empty, so this only
reports, and always ends with 0.
"""

import json
import sys
from pathlib import Path

from spec import Spec


def fields(value, path=""):
    """The path of every field, like `positions.market.id`. The items of a list count as one, and so do
    the entries of a map that has an address or a chain as its key."""
    if isinstance(value, list):
        return {name for item in value for name in fields(item, path)}
    if not isinstance(value, dict):
        return {path} if path and value is not None else set()
    names = {path} if path else set()
    for key, child in value.items():
        key = "*" if not key.isidentifier() else key
        names |= fields(child, f"{path}.{key}" if path else key)
    return names


def results(folder):
    """What each use case returned, for those that passed."""
    cases = json.loads((Path(folder) / "report.json").read_text())["cases"]
    return {case["id"]: json.loads(case["record"]["json"]) for case in cases if case["outcome"] == "passed" and (case["record"] or {}).get("json")}


def topmost(names):
    """Without the fields inside a field that is listed itself."""
    return sorted(name for name in names if not any(name.startswith(other + ".") for other in names))


def differences(ios, android, use_cases):
    """For each read in both: the fields that only iOS has, and the ones that only Android has."""
    for id in ios.keys() & android.keys():
        if use_cases[id]["risk"] == "read":
            here, there = fields(ios[id]), fields(android[id])
            yield id, topmost(here - there), topmost(there - here)


def main(arguments):
    if len(arguments) != 2:
        sys.exit(__doc__)
    ios, android = map(results, arguments)
    found = sorted(differences(ios, android, Spec().use_cases))
    if not found:
        print("No read passed in both runs")
        return
    same = [id for id, here, there in found if not here and not there]
    print(f"{len(found)} reads passed on both. {len(same)} have the same fields")
    for id, here, there in found:
        if here or there:
            print(f"\n{id}")
            print("\n".join([f"  only iOS:     {name}" for name in here] + [f"  only Android: {name}" for name in there]))


if __name__ == "__main__":
    main(sys.argv[1:])
