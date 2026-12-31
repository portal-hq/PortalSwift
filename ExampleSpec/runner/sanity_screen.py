# Created by Ahmed Ragab
"""Runs Smoke from the app's own Sanity screen, on an Android that Maestro can't drive.

The app signs its user up and runs the cases by itself. This starts it, waits for the end, and reads what the
app saved. A case passes only if the app's record and the screen both say so, as with Maestro.
"""

import time

import report
from app_session import now, on_or_off
from devices import DeviceError
from spec import time_limit

SUITE, START = "sanity.suite.smoke", "sanity.start"
PAGE_AREA = "android:id/content"
RUNNING, DONE, PASSED = "sanity.running", "sanity.done", "sanity.passed"
# How long the app gets to show the next page.
PAGE = 30
# For the sign-up, and for the app to report a time-out before this gives up.
MARGIN = 120
# The app keeps the names of its users to itself.
USER = "Signed up by the app"


def refuse_the_rest(options, device):
    """It has no choice of use cases, and the app leaves out most of what the longer suites need."""
    if options.suite != "smoke" or options.only:
        raise DeviceError(f"Only Smoke runs on {device.name}, and only as a whole, because Maestro can't drive it")


def run(parts, device, options):
    """The cases of Smoke, which is one journey."""
    (part,) = parts
    ids = [use_case["id"] for use_case in part.use_cases]
    limit = MARGIN + sum(map(time_limit, part.use_cases))
    started = now()
    device.open(launch_options(options))
    start(device)
    print(f"{part.title}, by the app itself", flush=True)
    error, is_late = wait_for_the_end(device, limit)
    records = device.runs(started)
    if is_late:
        device.close()
        # The app writes each run down as a crash before it starts, and this one is only late.
        records = [record | {"outcome": "failed", "reason": error} if record["outcome"] == "crashed" else record for record in records]
    if not records:
        reason = device.last_error(started) or error or "The app saved no run"
        return [report.Case(id, part.title, "notRun", reason) for id in ids]
    cases = report.judge_journey(ids, part.title, records, error)
    for case in cases:
        case.user = USER
    return cases


def launch_options(options):
    """The same as shared/sign-up.yaml, except that the Sanity screen opens."""
    return {
        "pe.environment": options.environment,
        "pe.backupMode": options.backup_mode,
        "pe.accountAbstraction": "off",
        "pe.signOut": "on",
        "pe.logLevel": "debug",
        "pe.enclave": on_or_off(options.enclave),
        "pe.presignatures": on_or_off(options.presignatures),
        "pe.preGeneratedWallet": on_or_off(options.pre_generated_wallet),
        "pe.askBeforeSigning": "off",
        "pe.open": "sanity",
    }


def start(device):
    screen = wait_for(device, SUITE)
    device.tap(screen[SUITE])
    # The button can be below the edge of the screen.
    device.swipe(screen[PAGE_AREA], screen[SUITE])
    device.tap(wait_for(device, START)[START])
    wait_for(device, RUNNING, DONE)


def wait_for(device, *ids):
    """What is on the screen as soon as one of these is."""
    end = time.monotonic() + PAGE
    while time.monotonic() < end:
        screen = device.on_screen()
        if screen.keys() & set(ids):
            return screen
        time.sleep(1)
    raise DeviceError(f"The app didn't show {' or '.join(ids)} in {PAGE} s")


def wait_for_the_end(device, seconds):
    """What went wrong, or None if the screen says that everything passed. Then, if it took too long."""
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        screen = device.on_screen()
        if DONE in screen:
            return None if PASSED in screen else "The Sanity screen doesn't say that everything passed", False
        if not device.is_open():
            return "The app closed", False
        time.sleep(3)
    return f"The app didn't finish in {seconds} s", True
