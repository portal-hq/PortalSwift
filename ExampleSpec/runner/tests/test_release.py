# Created by Ahmed Ragab
"""Tests for the release check, the Lifecycle suite and the builds. Nothing here talks to a device."""

import json
import subprocess
import sys
import tempfile
import unittest
from argparse import Namespace
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import builds
import devices
import lifecycle
import release
import releases
import sanity
from app_session import AppSession, Result

ADDRESSES = {"eip155": "0xabc"}


class ReleaseTests(unittest.TestCase):
    def check(self, *arguments, doctor=0, codes=None, missing=(), platform="ios"):
        """Each suite that ran as (suite, backup mode, only, device), the exit code and the summary."""
        ran = []

        def run_suite(options):
            if options.device in missing:
                raise devices.DeviceError(f"0 simulators are called {options.device}")
            self.assertEqual((options.app, options.environment, options.build), ("built.app", "production", "release"))
            ran.append((options.suite, options.backup_mode, options.only, options.device, options.spend_real_funds))
            folder = Path(tempfile.mkdtemp(dir=self.folder))
            (folder / "config.json").write_text(json.dumps({"app": {"build": {"sdkVersion": "9.0.0"}}}))
            return (codes or {}).get(options.suite, 0), folder

        kept = Path(self.folder) / "releases"
        with (
            mock.patch.object(sanity, "run_suite", run_suite), mock.patch.object(release.doctor, "check", return_value=doctor),
            mock.patch.object(lifecycle, "run", lambda options: run_suite(mock.Mock(**{**vars(options), "suite": "lifecycle", "spend_real_funds": False}))),
            mock.patch.object(release, "find_device", return_value=mock.Mock(**{"build.return_value": "built.app"})),
            mock.patch.object(releases, "RELEASES", kept),
            mock.patch("builtins.print"),
        ):
            code = release.main(["--platform", platform, *arguments])
        return ran, code, next(kept.glob(f"*/{platform}.md")).read_text()

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = folder.name

    def test_the_steps_run_in_order(self):
        ran, code, text = self.check()
        self.assertEqual(code, 0)
        self.assertEqual([suite for suite, *_ in ran], ["selftest", "full", "full", "assisted", "lifecycle", "smoke", "smoke"])
        self.assertEqual(ran[1][1:3], ("portal", []))
        self.assertEqual(ran[2][1:3], ("self", ["B1", "B2", "B3", "B4"]))
        self.assertEqual([device for *_, device, _ in ran[4:]], ["clean-ios-lifecycle", "clean-ios-16", "clean-ios-18"])
        self.assertIn("[Report](ios-full/report.md)", text)
        self.assertIn("--sdk 9.0.0", text)
        self.assertIn("real iPhone", text)

    def test_smoke_runs_on_the_oldest_android_too(self):
        ran, _, text = self.check(platform="android")
        self.assertEqual([device for suite, *_, device, _ in ran if suite == "smoke"], ["clean-android-6", "clean-android-13"])
        self.assertIn("| Smoke on clean-android-6 | Passed |", text)
        self.assertNotIn("Android 6", text.split("## By hand")[1])

    def test_real_funds_are_spent_only_when_asked(self):
        self.assertNotIn("mainnet", [suite for suite, *_ in self.check()[0]])
        ran = self.check("--spend-real-funds")[0]
        self.assertEqual([suite for suite, *_, spends in ran if spends], ["mainnet"])

    def test_a_failure_does_not_stop_the_rest(self):
        ran, code, text = self.check(codes={"full": 1}, missing=["clean-ios-16"])
        self.assertEqual((len(ran), code), (6, 2))
        self.assertIn("| Full, with backups at Portal | Failed |", text)
        self.assertRegex(text, r"\| Smoke on clean-ios-16 \| Not run \| .* \| production, release \| 0 simulators are called clean-ios-16 \|")

    def test_nothing_runs_when_the_check_itself_cannot_be_trusted(self):
        self.assertEqual(self.check(doctor=1)[:2], ([], 1))
        self.assertEqual(len(self.check(codes={"selftest": 1})[0]), 1)

    def test_some_steps_can_run_alone(self):
        self.assertEqual([suite for suite, *_ in self.check("--only", "lifecycle")[0]], ["lifecycle"])

    def test_a_check_in_parts_ends_with_one_page(self):
        self.check("--only", "selftest", "lifecycle", codes={"lifecycle": 1})
        text = self.check("--only", "lifecycle", "full")[2]
        steps = [line.split(" | ")[:2] for line in text.splitlines() if " | production, release | " in line]
        self.assertEqual(steps, [["| The report shows failures", "Passed"], ["| Lifecycle", "Passed"], ["| Full, with backups at Portal", "Passed"]])
        self.assertNotIn("Smoke on clean-ios-16", text)

    def test_a_whole_check_starts_a_new_page(self):
        self.check("--only", "mainnet", "--spend-real-funds")
        self.assertNotIn("Mainnet", self.check()[2])

    def test_a_rehearsal_is_not_kept_as_a_release(self):
        def folder(environment, build):
            return releases.folder(mock.Mock(environment=environment, build=build)).name

        self.assertEqual(folder("production", "release"), "releases")
        self.assertEqual({folder("staging", "release"), folder("production", "debug")}, {"rehearsals"})

    def test_a_check_does_not_compare_itself_with_itself(self):
        folder = Path(self.folder)
        for version, outcome in (("8.2.0", "failed"), ("9.0.0", "passed")):
            (folder / version / "ios-full").mkdir(parents=True)
            (folder / version / "ios-full" / "report.json").write_text(json.dumps({"cases": [{"part": "p", "id": "a", "outcome": outcome}]}))
        self.assertEqual(releases.last("ios", folder, besides="9.0.0"), {("p", "a"): "failed"})


class LifecycleTests(unittest.TestCase):
    def tell(self, id, platform="ios", on_device=(True, True, True), addresses=ADDRESSES, **options):
        """The cases of one story, and what happened on the device. `on_device` is what the app says each time it is asked."""
        done, answers = [], iter(on_device)

        def run(session, flows, **_):
            ids = [Path(flow).stem for flow in flows if not flow.startswith("shared/")]
            done.append(f"{session.device.platform}: {' '.join(Path(flow).stem for flow in flows)}")
            values = {id: json.dumps({"addresses": addresses if len(done) > 1 else ADDRESSES, "onDevice": next(answers)}) for id in ids if id == "wallet.state"}
            records = [{"useCaseID": id, "outcome": "passed", "duration": 1, "json": values.get(id)} for id in ids]
            return Result(records, dict.fromkeys(ids))

        def device(name):
            made = mock.Mock(platform=name, keeps_keys=name == "ios")
            for action in ("install", "uninstall", "close", "back_up_data", "restore_data"):
                getattr(made, action).side_effect = lambda *_, action=action: done.append(action) or True
            return made

        title, tell, _ = lifecycle.STORIES[id]
        settings = {"previous_app": None, "before_redesign": False, "other_app": None, "other_device": None, **options}
        story = lifecycle.Story(title, lifecycle.Spec(), device(platform), mock.Mock(**settings), Path("/tmp"))
        with mock.patch.object(AppSession, "run", run), mock.patch.dict(lifecycle.DEVICES, ios=lambda _: device("ios"), android=lambda _: device("android")):
            try:
                tell(story, "new.app")
            except lifecycle.Ended:
                pass
        return story.cases, done

    def test_a_reinstall_on_ios_keeps_the_wallet(self):
        cases, done = self.tell("L3")
        self.assertEqual({case.outcome for case in cases}, {"passed"})
        self.assertEqual(done[1:3], ["uninstall", "install"])
        self.assertNotIn("recover", " ".join(done))

    def test_a_reinstall_on_android_needs_the_backup(self):
        cases, done = self.tell("L3", "android", on_device=(True, False, True))
        self.assertEqual({case.outcome for case in cases}, {"passed"})
        self.assertIn("android: backup.password.recover", done)

    def test_another_address_fails(self):
        cases, done = self.tell("L2", addresses={"eip155": "0xdef"})
        self.assertEqual((cases[-1].id, cases[-1].outcome), ("same addresses", "failed"))
        self.assertNotIn("signing.personalSign", " ".join(done))

    def test_an_update_keeps_the_wallet(self):
        cases, done = self.tell("L1", previous_app="old.app")
        self.assertEqual({case.outcome for case in cases}, {"passed"})
        self.assertEqual([step for step in done if ":" not in step], ["uninstall", "install", "install"])

    def test_an_update_can_start_from_the_older_design(self):
        address = "0x" + "a1" * 20
        for on_screen, outcome in ((address, "passed"), ("0x" + "b2" * 20, "failed")):
            with mock.patch.object(lifecycle.maestro, "screen", return_value=f'"text": "Eth: {on_screen}"'):
                cases, done = self.tell("L1", previous_app="old.app", before_redesign=True, addresses={"eip155": address})
            self.assertEqual(done[:4], ["uninstall", "install", "ios: ios", "install"])
            self.assertEqual(next(case.outcome for case in cases if case.id == "same address"), outcome)

    def test_the_apps_it_was_given_stay_out_of_the_saved_config(self):
        options = Namespace(platform="ios", app=Path("new.app"), previous_app=Path("old.app"))
        self.assertEqual(sanity.config_of([], options), {"options": {"platform": "ios"}, "app": None})

    def test_a_wallet_goes_to_the_other_platform_and_back(self):
        cases, done = self.tell("L4", on_device=(True, False, True) * 2, other_app="other.apk")
        self.assertEqual({case.outcome for case in cases}, {"passed"})
        self.assertEqual([step.split(":")[0] for step in done if "recover" in step], ["android", "ios"])
        self.assertEqual(len({case.user for case in cases}), 2)

    def test_what_is_missing_is_said(self):
        for id, option in (("L1", "--previous-app"), ("L4", "--other-app")):
            with self.assertRaisesRegex(lifecycle.CantRun, option):
                self.tell(id)

    def test_a_restore_that_restored_nothing_proves_nothing(self):
        phone = object.__new__(devices.AndroidEmulator)
        with mock.patch.object(phone, "_shell"), mock.patch.object(phone, "_saved", return_value=[]):
            self.assertFalse(phone.restore_data())

    def test_an_older_build_goes_over_a_newer_one(self):
        phone = object.__new__(devices.AndroidEmulator)
        phone.id = "emulator-5554"
        with mock.patch.object(devices, "adb", return_value="adb"), mock.patch.object(devices, "output_of") as command:
            phone.install("older.apk")
        self.assertIn("-d", command.call_args.args)

    def test_a_device_that_keeps_a_wallet_is_refused_before_the_build(self):
        phone = mock.Mock(**{"refuse_if_needed.side_effect": devices.DeviceError("no")})
        with mock.patch.dict(lifecycle.DEVICES, {"ios": lambda name: phone}), self.assertRaises(devices.DeviceError):
            lifecycle.run(mock.Mock(platform="ios", only=[]))
        phone.build.assert_not_called()

    def test_it_has_a_device_of_its_own(self):
        names = []
        phone = mock.Mock(**{"refuse_if_needed.side_effect": devices.DeviceError("no")})
        with mock.patch.dict(lifecycle.DEVICES, {"ios": lambda name: names.append(name) or phone}), self.assertRaises(devices.DeviceError):
            lifecycle.run(mock.Mock(platform="ios", device=None, only=[]))
        self.assertEqual(names, ["clean-ios-lifecycle"])


class BuildTests(unittest.TestCase):
    def test_a_published_sdk_comes_from_its_tag_and_leaves_the_project_alone(self):
        with tempfile.TemporaryDirectory() as folder:
            repo = Path(folder)
            for file in ("SPM Example/App.swift", "SPM Example/build/old", "ExampleSpec/catalog.json", "ExampleSpec/test-users.local.json"):
                (repo / file).parent.mkdir(parents=True, exist_ok=True)
                (repo / file).write_text("mine")
            commands = []

            def run(command, **_):
                commands.append(command)
                if command[0] == "git":
                    (Path(command[-1]) / "SPM Example").mkdir(parents=True)
                    (Path(command[-1]) / "SPM Example" / "Old.swift").touch()
                    (Path(command[-1]) / "Package.swift").touch()
                else:
                    copy = Path(command[command.index("-project") + 1]).parent.parent
                    self.files = sorted(str(file.relative_to(copy)) for file in copy.rglob("*") if file.is_file())
                return subprocess.CompletedProcess(command, 0, "", "")

            with mock.patch.object(builds.subprocess, "run", run):
                app = builds.ios(repo, "phone", "release", "9.0.0")
        self.assertIn("9.0.0", commands[0])
        self.assertIn("Release", commands[1])
        # The release may depend on other packages than this source.
        self.assertNotIn("-onlyUsePackageVersionsFromResolvedFile", commands[1])
        self.assertEqual(self.files, ["ExampleSpec/catalog.json", "Package.swift", "SPM Example/App.swift"])
        self.assertIn("SPM Example/build/sdk-9.0.0/Build/Products/Release-iphonesimulator", str(app))

    def test_a_failed_build_shows_only_its_errors(self):
        result = subprocess.CompletedProcess([], 1, "KEY = secret\nmain.swift:1: error: oops\n  why\nKEY = secret", "e: Main.kt: oh")
        with mock.patch.object(builds.subprocess, "run", return_value=result), self.assertRaises(builds.BuildError) as raised:
            builds.android(Path("/repo"), "release", builds.LOCAL)
        self.assertEqual(str(raised.exception), "The build failed:\nmain.swift:1: error: oops\n  why\ne: Main.kt: oh")


if __name__ == "__main__":
    unittest.main()
