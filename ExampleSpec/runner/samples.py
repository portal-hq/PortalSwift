#!/usr/bin/env python3
# Created by Ahmed Ragab
"""Saves the results of a run as the samples that the unit tests try every check on:

    python3 ExampleSpec/runner/samples.py sanity-runs/<run> [<run>…]

A sample that exists keeps its values and gets the fields that are new, so a run on iOS and one on
Android make one sample together. To start one again, delete its file first. A sample with `"madeUp": true`
was written by hand, because nothing could run the use case yet. A run replaces it.
"""

import argparse
import json
import re
from pathlib import Path

from spec import FOLDER, Spec

ID = re.compile(r"c[a-z0-9]{24}")
MOST_FIELDS = 12
# These name our own account at a partner. The samples are public.
LEFT_OUT = ("accountId", "externalId", "externalCustomerId", "externalSessionId")


def shortened(value, used, texts=None, path=""):
    """One item of each list and a few fields of each big object, but everything in `used`: a check that
    looks for a text in a list needs the whole list. `texts` has what such a check looks for, by path. In a
    list of objects, the first one with that text is enough."""
    texts = texts or {}
    if isinstance(value, dict):
        names = [name for name in value if name not in LEFT_OUT]
        if len(names) > MOST_FIELDS:
            first = names[:3]
            names = [name for name in names if name in first or any(one.startswith(f"{path}{name}") for one in used)]
        return {name: shortened(value[name], used, texts, f"{path}{name}.") for name in names}
    if isinstance(value, list):
        if path.rstrip(".") in used and not any(isinstance(item, (dict, list)) for item in value):
            return value
        text = texts.get(path.rstrip("."))
        found = next((index for index, item in enumerate(value) if text and text in json.dumps(item)), 0)
        kept = [index for index in range(len(value)) if index in (0, found) or any(one.startswith(f"{path}{index}.") for one in used)]
        return [shortened(value[index], used, texts, f"{path}{index}.") for index in kept]
    return "id" if isinstance(value, str) and ID.fullmatch(value) else value


def merged(old, new):
    if isinstance(old, dict) and isinstance(new, dict):
        return old | {name: merged(old[name], value) if name in old else value for name, value in new.items()}
    if isinstance(old, list) and isinstance(new, list) and old and new:
        return [merged(old[0], new[0])] + old[1:]
    return new if old in (None, [], {}) else old


def used_paths(use_case):
    paths = use_case["highlights"] + [check["path"] for check in use_case["checks"]]
    paths += [check["value"] for check in use_case["checks"] if check["type"] == "sameAddress"]
    return {one for path in paths for one in (path.values() if isinstance(path, dict) else [path])}


def texts_in_lists(use_case):
    return {check["path"]: check["value"] for check in use_case["checks"] if check["type"] == "contains" and isinstance(check["path"], str)}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("runs", nargs="+", type=Path)
    spec = Spec()
    for run in parser.parse_args().runs:
        for case in json.loads((run / "report.json").read_text())["cases"]:
            use_case = spec.use_cases.get(case["id"])
            result = (case.get("record") or {}).get("json")
            if use_case is None or case["outcome"] != "passed" or result is None:
                continue
            sample = shortened(json.loads(result), used_paths(use_case), texts_in_lists(use_case))
            file = FOLDER / "samples" / f"{case['id']}.json"
            old = json.loads(file.read_text()) if file.exists() else None
            if old and old.get("madeUp"):
                old = None
            new = merged(old, sample)
            if new != old:
                file.write_text(json.dumps(new, indent=2, ensure_ascii=False) + "\n")
                print("Updated" if old else "Added", file.name)


if __name__ == "__main__":
    main()
