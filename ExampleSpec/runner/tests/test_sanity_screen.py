# Created by Ahmed Ragab
"""Tests for Smoke on an Android that Maestro can't drive. Nothing here talks to a device."""

import sys
import unittest
from argparse import Namespace
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import devices
import sanity
import sanity_screen
from spec import Spec

SUITES = {"android:id/content": (540, 900), "sanity.suite.smoke": (540, 500), "sanity.start": (540, 1700)}
RUNNING = {"sanity.running": (1, 1)}
PASSED = {"sanity.done": (1, 1), "sanity.passed": (1, 1)}
FAILED = {"sanity.done": (1, 1), "sanity.failed": (1, 1)}


class Clock:
    """Time passes only when someone waits."""

    def __init__(self):
        self.seconds = 0

    def monotonic(self):
        return self.seconds

    def sleep(self, seconds):
        self.seconds += seconds


class SanityScreenTests(unittest.TestCase):
    def setUp(self):
        self.parts = Spec().parts("smoke", "android")
        self.ids = [use_case["id"] for use_case in self.parts[0].use_cases]

    def records(self, count=None, last="passed"):
        records = [{"useCaseID": id, "outcome": "passed", "duration": 1} for id in self.ids[:count]]
        records[-1]["outcome"] = last
        return records

    def smoke(self, *screens, records=(), is_open=True, last_error=None, suite="smoke", only=()):
        """The cases of a run that shows these pages one after the other, and then stays on the last one."""
        pages = iter(screens)
        shown = {}

        def on_screen():
            shown["page"] = next(pages, shown.get("page"))
            return shown["page"]

        options = Namespace(
            suite=suite, only=list(only), environment="production", backup_mode="portal", enclave=False, presignatures=False, pre_generated_wallet=True
        )
        self.device = mock.Mock(**{"runs.return_value": list(records), "is_open.return_value": is_open, "last_error.return_value": last_error})
        self.device.on_screen.side_effect = on_screen
        with mock.patch.object(sanity_screen, "time", Clock()), mock.patch("builtins.print"):
            return sanity_screen.run(self.parts, self.device, options)

    def outcomes(self, *screens, **more):
        return [case.outcome for case in self.smoke(*screens, **more)]

    def test_smoke_is_one_journey(self):
        """The app's records can't be told apart otherwise."""
        self.assertEqual([part.journey for part in self.parts], ["smoke"])

    def test_it_passes_when_the_app_and_the_screen_say_so(self):
        # The first page is still moving, and so is one in the middle.
        cases = self.smoke({}, SUITES, SUITES, RUNNING, {}, RUNNING, PASSED, records=self.records())
        self.assertEqual([case.id for case in cases], self.ids)
        self.assertEqual(sanity.exit_code(cases), 0)
        self.assertEqual([call.args for call in self.device.tap.call_args_list], [((540, 500),), ((540, 1700),)])
        options = self.device.open.call_args.args[0]
        self.assertEqual((options["pe.environment"], options["pe.signOut"], options["pe.open"]), ("production", "on", "sanity"))

    def test_a_case_that_failed_ends_it(self):
        outcomes = self.outcomes(SUITES, SUITES, RUNNING, FAILED, records=self.records(3, last="failed"))
        self.assertEqual(outcomes, ["passed", "passed", "failed"] + ["notRun"] * (len(self.ids) - 3))

    def test_a_case_without_a_record_never_passes(self):
        self.assertEqual(self.outcomes(SUITES, SUITES, RUNNING, PASSED, records=self.records(-1))[-1], "failed")

    def test_it_does_not_pass_when_the_screen_says_something_else(self):
        self.assertEqual(self.outcomes(SUITES, SUITES, RUNNING, FAILED, records=self.records())[-1], "failed")

    def test_a_suite_that_never_ends_is_stopped_and_fails(self):
        cases = self.smoke(SUITES, SUITES, RUNNING, records=self.records(2))
        self.assertEqual([case.outcome for case in cases][:3], ["passed", "passed", "failed"])
        self.assertIn("didn't finish", cases[2].reason)
        self.device.close.assert_called_once()

    def test_a_case_that_never_ends_is_not_a_crash(self):
        """The app writes a run down as a crash before it starts, and removes that when the run ends."""
        cases = self.smoke(SUITES, SUITES, RUNNING, records=self.records(3, last="crashed"))
        self.assertEqual([case.outcome for case in cases][:4], ["passed", "passed", "failed", "notRun"])
        self.assertIn("didn't finish", cases[2].reason)

    def test_the_app_gets_longer_than_its_own_time_limits(self):
        self.smoke(SUITES, SUITES, RUNNING, records=self.records(2))
        clock = 3 * self.device.is_open.call_count
        self.assertGreater(clock, sum(map(sanity_screen.time_limit, self.parts[0].use_cases)))

    def test_a_crash_is_found_at_once(self):
        cases = self.smoke(SUITES, SUITES, RUNNING, {}, records=self.records(2, last="crashed"), is_open=False)
        self.assertEqual([case.outcome for case in cases][:3], ["passed", "crashed", "notRun"])
        self.assertEqual(self.device.is_open.call_count, 1)

    def test_a_user_that_could_not_sign_up_is_the_reason(self):
        cases = self.smoke(SUITES, SUITES, RUNNING, FAILED, last_error="Couldn't sign up. 403")
        self.assertEqual({(case.outcome, case.reason) for case in cases}, {("notRun", "Couldn't sign up. 403")})
        self.assertEqual(sanity.exit_code(cases), 1)

    def test_a_run_that_saved_nothing_never_passes(self):
        self.assertEqual(set(self.outcomes(SUITES, SUITES, RUNNING, PASSED)), {"notRun"})

    def test_a_tap_that_did_not_start_it_is_an_error(self):
        with self.assertRaisesRegex(devices.DeviceError, "didn't show sanity.running or sanity.done"):
            self.smoke(SUITES)

    def test_nothing_but_the_whole_of_smoke_is_accepted(self):
        phone = mock.Mock(runs_maestro=False)
        for suite, only in (("quick", []), ("smoke", ["wallet.create"])):
            with mock.patch.object(sanity, "find_device", return_value=phone), self.assertRaisesRegex(devices.DeviceError, "Only Smoke runs"):
                sanity.run_suite(Namespace(suite=suite, only=only))
        phone.prepare.assert_not_called()


if __name__ == "__main__":
    unittest.main()
