# Created by Ahmed Ragab
"""The Lifecycle suite: does a wallet survive what happens to an app on a phone?

    python3 ExampleSpec/runner/sanity.py lifecycle --platform ios

    L1  update             an older app makes the wallet, and this one is installed over it
    L2  relaunch           the app is closed and opened again
    L3  reinstall          the app is deleted and installed again
    L4  another platform   a backup made on iOS is recovered on Android, and the other way round
    L5  restore            Android restores its own backup of the app's data

    --only           some of them, like: --only L2 L3
    --previous-app   the older app for L1. Build it from the tag of the last release
    --before-redesign  that app still has the older design, so another flow drives it. Its environment and
                     backup mode were chosen when it was built, so give the same ones here
    --other-app      the app of the other platform for L4
    --other-device   its device

L3 and L5 delete the app, so this has devices of its own, without a long-lived test user:
clean-ios-lifecycle and clean-android-lifecycle. A case that lacks something is reported as "Not run".
"""

import re
import secrets
import sys
import time
from pathlib import Path

import builds
import maestro
import report
import sanity
from app_session import SIGN_IN, SIGN_UP, AppSession, now
from devices import DEVICES, REPO, DeviceError
from generate_flows import path_of
from spec import Spec

CREATE, BACK_UP, RECOVER = "wallet.create", "backup.password.backup", "backup.password.recover"
STATE, SIGN = "wallet.state", "signing.personalSign"


class Ended(Exception):
    """A step of a case didn't pass, so the rest of it makes no sense."""


class CantRun(Exception):
    """What a case needs and doesn't have."""


class Story:
    """One user, from a new wallet to the end of a case. Collects how each step went."""

    def __init__(self, title, spec, device, options, folder):
        self.title, self.spec, self.device, self.options, self.folder = title, spec, device, options, folder
        self.username, self.password = sanity.new_user(device), secrets.token_urlsafe(16)
        self.cases = []

    def run(self, start, *ids, device=None):
        """Signs in or up, or goes on as the app was left if `start` is None. Returns the result."""
        pictures = self.folder / "screenshots" / report.folder_of(self.title) / f"{len(self.cases):02d}"
        session = AppSession(device or self.device, self.options, self.username, self.password, pictures=pictures)
        result = session.run([start] * bool(start) + [path_of(self.spec.use_cases[id]) for id in ids])
        if start and result.errors.get(Path(start).stem):
            self.expect(Path(start).stem, False, result.last_error or result.errors[Path(start).stem])
        self.cases += [self._named(case) for case in report.judge_alone(ids, self.title, result.records, result.errors)]
        if any(case.outcome != "passed" for case in self.cases):
            raise Ended
        return result

    def expect(self, name, is_right, otherwise):
        """A step that isn't a use case, like "same address"."""
        self.cases.append(self._named(report.Case(name, self.title, "passed" if is_right else "failed", "" if is_right else otherwise)))
        if not is_right:
            raise Ended

    def _named(self, case):
        case.user = self.username
        return case

    def new_wallet(self, *more, device=None):
        """Makes a user with a wallet, and returns its addresses."""
        return self.run(SIGN_UP, CREATE, *more, STATE, device=device).value_of(STATE)["addresses"]

    def new_wallet_in_older_design(self):
        """The same in an app that saves no records. Returns the EVM address on its screen."""
        flow = f"old-app/{self.device.platform}.yaml"
        errors = AppSession(self.device, self.options, self.username, self.password).run([flow]).errors
        self.expect("new wallet in the older app", not any(errors.values()), "; ".join(filter(None, errors.values())))
        address = re.search(r"0x[0-9a-fA-F]{40}", maestro.screen(self.device))
        self.expect("the older app shows its address", address, "No EVM address is on its screen")
        return address.group()

    def is_here(self, addresses, device=None, start=None):
        """The same wallet is on the device, and it signs."""
        self.is_known(addresses, True, device, start)
        self.run(None, SIGN, device=device)

    def is_known(self, addresses, on_device, device=None, start=None):
        state = self.run(start, STATE, device=device).value_of(STATE)
        self.expect("same addresses", state["addresses"] == addresses, "The wallet has other addresses now")
        words = {True: "The app says that the wallet isn't on this device", False: "The app says that the wallet is on this device"}
        self.expect("on this device" if on_device else "not on this device", state["onDevice"] == on_device, words[on_device])

    def recover(self, addresses, start=None, device=None):
        """The wallet is gone from this device, the app says so, and the backup brings it back."""
        self.is_known(addresses, False, device, start)
        self.run(None, RECOVER, device=device)
        self.is_here(addresses, device)


def update(story, app):
    if not story.options.previous_app:
        raise CantRun("It needs --previous-app, the app of the last release")
    story.device.uninstall()
    story.device.install(story.options.previous_app)
    if story.options.before_redesign:
        address = story.new_wallet_in_older_design()
        story.device.install(app)
        addresses = story.run(SIGN_IN, STATE).value_of(STATE)["addresses"]
        story.expect("same address", addresses["eip155"] == address, "The wallet has another address now")
        story.is_here(addresses)
        return
    addresses = story.new_wallet()
    story.device.install(app)
    story.is_here(addresses, start=SIGN_IN)


def relaunch(story, app):
    addresses = story.new_wallet()
    story.device.close()
    story.is_here(addresses)


def reinstall(story, app):
    addresses = story.new_wallet(BACK_UP)
    story.device.uninstall()
    story.device.install(app)
    if story.device.keeps_keys:
        story.is_here(addresses, start=SIGN_IN)
    else:
        story.recover(addresses, start=SIGN_IN)


def move(story, app):
    """There, and back with another user."""
    if not story.options.other_app:
        raise CantRun("It needs --other-app, the app of the other platform")
    other_platform = next(platform for platform in DEVICES if platform != story.device.platform)
    other = DEVICES[other_platform](story.options.other_device or own_device(other_platform))
    other.install(story.options.other_app)
    for start, end in ((story.device, other), (other, story.device)):
        story.username = sanity.new_user(start)
        addresses = story.new_wallet(BACK_UP, device=start)
        story.recover(addresses, start=SIGN_IN, device=end)


def restore(story, app):
    addresses = story.new_wallet(BACK_UP)
    story.device.back_up_data()
    story.device.uninstall()
    story.device.install(app)
    story.expect("data restored", story.device.restore_data(), "Android restored nothing, so this proves nothing")
    story.recover(addresses, start=SIGN_IN)


STORIES = {
    "L1": ("L1 Update", update, ("ios", "android")),
    "L2": ("L2 Relaunch", relaunch, ("ios", "android")),
    "L3": ("L3 Reinstall", reinstall, ("ios", "android")),
    "L4": ("L4 Another platform", move, ("ios", "android")),
    "L5": ("L5 Restore from a backup of Android", restore, ("android",)),
}


def own_device(platform):
    return f"clean-{platform}-lifecycle"


def run(options):
    """Returns the exit code and the folder of the report."""
    began, started = time.time(), now()
    device = DEVICES[options.platform](options.device or own_device(options.platform))
    if any(id in ("L1", "L3", "L5") for id in options.only or STORIES):
        # Before a long build, and not in the middle of a case.
        device.refuse_if_needed()
    app = options.app or device.build(options)
    folder = sanity.new_folder(device, "lifecycle")
    spec, cases = Spec(), []
    for id, (title, tell, platforms) in STORIES.items():
        if options.platform not in platforms or options.only and id not in options.only:
            continue
        print(title)
        device.install(app)
        story = Story(title, spec, device, options, folder)
        try:
            tell(story, app)
        except CantRun as problem:
            story.cases.append(report.Case(id, title, "notRun", str(problem)))
        except Ended:
            pass
        except (DeviceError, maestro.MaestroError) as error:
            story.cases.append(report.Case(id, title, "failed", str(error)))
        cases += story.cases
    sanity.write_report(folder, "lifecycle", cases, device, options, began, started)
    return sanity.exit_code(cases), folder


def add_arguments(parser):
    """The ones that the release check has too."""
    parser.add_argument("--previous-app", type=Path)
    parser.add_argument("--before-redesign", action="store_true")
    parser.add_argument("--other-app", type=Path)
    parser.add_argument("--other-device")


def main(arguments):
    parser = sanity.argument_parser(__doc__)
    parser.add_argument("--only", nargs="+", choices=list(STORIES))
    add_arguments(parser)
    try:
        code, folder = run(parser.parse_args(arguments))
    except (DeviceError, builds.BuildError, maestro.MaestroError) as error:
        print(error)
        return 2
    print(f"Report: {folder.relative_to(REPO)}/report.md")
    return code


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
