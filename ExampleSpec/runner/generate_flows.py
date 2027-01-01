#!/usr/bin/env python3
# Created by Ahmed Ragab
"""Writes the Maestro flows that follow from the catalog, one short flow in each file.

    python3 ExampleSpec/runner/generate_flows.py          # write them
    python3 ExampleSpec/runner/generate_flows.py --check  # only say if they are out of date

flows/<group>/<use case>.yaml   runs one use case
flows/journeys/<journey>.yaml   runs the use cases of a journey in one session, through the menus
flows/menus/<group>.yaml        checks that a group lists its use cases and opens one
flows/mainnet/<use case>.yaml   spends real funds. Only the Mainnet suite runs these

flows/shared/, flows/old-app/ and flows/tour.yaml are written by hand. No flow has a condition or a loop, and each finds controls only
by their ID, so a flow can become a native test line by line.
"""

import sys

from spec import FOLDER, Spec, fields_of, time_limit

FLOWS = FOLDER / "flows"
WRITTEN_BY_HAND = ("shared/", "old-app/", "tour.yaml")
# The app reports a time-out itself, so the flow waits a little longer than the app does.
MARGIN = 20


# Every launch says which options it tests, so one saved on the device can't change a run.
SDK_OPTIONS = """\
      pe.enclave: "${ENCLAVE}"
      pe.presignatures: "${PRESIGNATURES}"
      pe.preGeneratedWallet: "${PRE_GENERATED_WALLET}"
      pe.askBeforeSigning: "off"
"""
# The only flows that spend real funds. AppSession refuses this folder outside the Mainnet suite.
REAL_FUNDS = "mainnet/"


def header(name):
    return (
        "# Written by runner/generate_flows.py. Change catalog.json and run it again.\n"
        f"appId: ${{APP_ID}}\nname: {name}\n---\n"
    )


def tap(id):
    return f'- tapOn: {{ id: "{id}" }}\n'


def wait_for(id, seconds):
    return f'- extendedWaitUntil: {{ visible: {{ id: "{id}" }}, timeout: {int(seconds * 1000)} }}\n'


def find(id, direction="DOWN"):
    return f'- scrollUntilVisible: {{ element: {{ id: "{id}" }}, direction: {direction} }}\n'


def run(use_case, screenshot):
    """From the open screen of a use case to its result."""
    id = f"usecase.{use_case['id']}"
    steps = wait_for(f"{id}.idle", 60)
    if name := use_case.get("person", {}).get("types"):
        steps += tap(f"{id}.input.{name}") + f'- inputText: "${{{name.upper()}}}"\n'
    steps += tap(f"{id}.run")
    if any(field["type"] == "secret" for field in fields_of(use_case)):
        steps += wait_for("sheet.password.input", 10)
        steps += tap("sheet.password.input") + '- inputText: "${PASSWORD}"\n' + tap("sheet.password.continue")
    if use_case["risk"] == "mainnet":
        steps += wait_for("sheet.confirm.send", 120) + tap("sheet.confirm.send")
    if answer := use_case.get("answer"):
        steps += wait_for(answer["after"], 60) + tap(answer["tap"])
    steps += wait_for(f"{id}.done", time_limit(use_case) + MARGIN)
    # An assertion would wait for 17 seconds after a failure, although how a run ended doesn't change any more.
    return steps + f"- takeScreenshot: {screenshot}\n" + wait_for(f"{id}.passed", 2)


def path_of(use_case):
    return f"{REAL_FUNDS if use_case['risk'] == 'mainnet' else use_case['group'] + '/'}{use_case['id']}.yaml"


def use_case_flow(use_case):
    id = use_case["id"]
    launch = f'- launchApp:\n    arguments:\n      pe.open: "{id}"\n      pe.inputs: "${{INPUTS}}"\n      pe.logLevel: "debug"\n{SDK_OPTIONS}'
    if use_case["risk"] == "mainnet":
        # The switch in Settings may be off on this device.
        launch += '      pe.confirmRealFunds: "on"\n'
    return header(id) + launch + run(use_case, id)


def journey_flow(journey, spec):
    prepared = "sign-in" if spec.role_of_journey(journey) else "sign-up"
    start = "skip-sign-in" if journey["account"] == "none" else prepared
    steps = f"- runFlow: ../shared/{start}.yaml\n"
    # Home stays where it was left, so a group above the last one is found by scrolling up.
    order = [group["id"] for section in spec.catalog["sections"] for group in section["groups"]]
    last = 0
    for number, id in enumerate(journey["useCases"], 1):
        use_case = spec.use_cases[id]
        group = use_case["group"]
        steps += f"\n# {number}. {use_case['title']}\n"
        if order.index(group) < last:
            # To the top first. A row that comes into view from above stops half under the header, where a tap misses it.
            steps += find("home.search", "UP") + "- waitForAnimationToEnd: { timeout: 3000 }\n"
        steps += find(f"group.{group}")
        steps += tap(f"group.{group}")
        last = order.index(group)
        steps += find(f"usecase.{id}.row") + tap(f"usecase.{id}.row")
        steps += run(use_case, f"{number:02d}-{id}")
        steps += tap("nav.back") * 2
    return header(f"journey-{journey['id']}") + steps


def menu_flow(group, use_cases):
    """Opens the first use case before it goes through the list, because a row that is scrolled back
    into view can stay half under the header, where a tap misses it."""
    first = use_cases[0]["id"]
    # A tap that comes while the app still opens is lost.
    steps = f"- launchApp:\n    arguments:\n{SDK_OPTIONS}- waitForAnimationToEnd: {{ timeout: 10000 }}\n"
    steps += find(f"group.{group}") + tap(f"group.{group}")
    steps += find(f"usecase.{first}.row") + tap(f"usecase.{first}.row")
    steps += wait_for(f"usecase.{first}.idle", 60) + f'- assertVisible: {{ id: "usecase.{first}.run" }}\n'
    steps += tap("nav.back")
    steps += "".join(find(f"usecase.{use_case['id']}.row") for use_case in use_cases)
    steps += f"- takeScreenshot: menu-{group}\n"
    steps += tap("nav.back") + find(f"group.{group}")
    return header(f"menu-{group}") + steps


def flows(spec):
    """Every generated flow, by its path in flows/."""
    result = {}
    for use_case in spec.use_cases.values():
        if "available" in use_case["platforms"].values():
            result[path_of(use_case)] = use_case_flow(use_case)
    for journey in spec.catalog["journeys"]:
        # runner/pairs.py and runner/mainnet.py run the use cases one after the other: two users can't share
        # a flow, and one that spends has to know how the last one ended.
        if journey["account"] == "pair" or "mainnet" in journey["suites"]:
            continue
        result[f"journeys/{journey['id']}.yaml"] = journey_flow(journey, spec)
    for group, use_cases in spec.groups().items():
        result[f"menus/{group}.yaml"] = menu_flow(group, use_cases)
    return result


def on_disk():
    files = {str(file.relative_to(FLOWS)): file for file in FLOWS.rglob("*.yaml")}
    return {path: file.read_text() for path, file in files.items() if not path.startswith(WRITTEN_BY_HAND)}


def outdated(spec):
    """The files that differ from what the catalog asks for."""
    wanted, found = flows(spec), on_disk()
    return sorted(path for path in wanted.keys() | found.keys() if wanted.get(path) != found.get(path))


def write(spec):
    wanted = flows(spec)
    for path in on_disk().keys() - wanted.keys():
        (FLOWS / path).unlink()
    for path, text in wanted.items():
        (FLOWS / path).parent.mkdir(parents=True, exist_ok=True)
        (FLOWS / path).write_text(text)
    return len(wanted)


if __name__ == "__main__":
    spec = Spec()
    problems = spec.problems()
    if problems:
        sys.exit("The catalog has mistakes:\n" + "\n".join(problems))
    if "--check" in sys.argv:
        changed = outdated(spec)
        sys.exit("Out of date, run generate_flows.py: " + ", ".join(changed) if changed else 0)
    print(f"Wrote {write(spec)} flows")
