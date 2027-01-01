# Created by Ahmed Ragab
"""Tests for the report, from what Maestro and the app left behind after a real run. The files are in
saved/: one use case passed, one failed, one ran out of time and one closed the app. A fifth was asked
for, and Maestro never ran it."""

import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock
from xml.etree import ElementTree

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import devices
import maestro
import releases
import report
import sanity
from app_session import AppSession, flow_values
from spec import Spec

SAVED = Path(__file__).resolve().parent / "saved"
ASKED = ["wallet.create", "signing.ethSign", "qa.drill.hang", "dapp.browser", "signing.personalSign"]
LOG = [
    {"date": "2026-12-29T09:31:00.500Z", "level": "debug", "source": "sdk", "message": 'body {"traceId":"4bf92f3577b34da6a3ce929d0e0e4736"}', "run": {"id": "2"}},
    {"date": "2026-12-29T09:33:00.500Z", "level": "info", "source": "useCase", "message": "of another run", "run": {"id": "4"}},
]


def options(suite="full"):
    return mock.Mock(suite=suite, only=[], environment="staging", backup_mode="portal", enclave=False, presignatures=False, pre_generated_wallet=True)


def saved_cases():
    """The way of a real run: Maestro's output and the app's records become cases."""
    with tempfile.TemporaryDirectory() as folder:
        program = Path(folder) / "maestro"
        program.write_text(f"#!/bin/sh\ncat '{SAVED}/maestro.txt'\n")
        program.chmod(0o755)
        device = mock.Mock(id="1", app_id="app")
        with mock.patch.object(maestro, "command", return_value=str(program)), mock.patch("builtins.print"):
            errors = maestro.run(device, ASKED, flow_values(device, options(), "name", "pass"), Path(folder))
    return report.judge_alone(ASKED, "Normal account", devices.lines_of((SAVED / "runs.jsonl").read_text()), errors)


class SavedRunTests(unittest.TestCase):
    def setUp(self):
        self.cases = saved_cases()
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.folder = Path(temporary.name)

    def write(self, before=None):
        picture = self.folder / "screenshots" / "normal-account" / "signing.ethSign.png"
        picture.parent.mkdir(parents=True)
        picture.touch()
        report.write(self.folder, "T", self.cases, [("SDK", "9")], LOG, {"options": {}}, before)
        return (self.folder / "report.md").read_text()

    def test_each_case_ends_as_what_it_was(self):
        self.assertEqual([case.outcome for case in self.cases], ["passed", "failed", "failed", "crashed", "failed"])
        self.assertEqual(self.cases[2].reason, "Timed out after 3 s")

    def test_a_file_that_was_skipped_never_passes(self):
        self.assertEqual((self.cases[-1].outcome, self.cases[-1].reason), ("failed", "The test didn't run"))

    def test_a_crash_comes_first(self):
        text = self.write()
        self.assertLess(text.index("## Crashed (1)"), text.index("## Failed (3)"))

    def test_a_failure_can_be_understood_without_the_app(self):
        own = self.write().split("### signing.ethSign")[1].split("###")[0]
        for part in (
            "- Step: Ask who signed", "- Checks: Signature isn't empty: Got nothing", "- Trace ID: 4bf92f3577b34da6a3ce929d0e0e4736",
            "(<screenshots/normal-account/signing.ethSign.png>)", "09:31:00.500 debug sdk",
        ):
            self.assertIn(part, own)
        self.assertNotIn("of another run", own)

    def test_what_is_newly_broken_comes_before_what_was_broken_already(self):
        before = {("Normal account", "signing.ethSign"): "failed", ("Normal account", "qa.drill.hang"): "passed", ("J1", "qa.drill.hang"): "failed"}
        text = self.write(before)
        new, old = text.index("## Failed, new since the last release (2)"), text.index("## Failed last time too (1)")
        self.assertTrue(new < text.index("| qa.drill.hang") < old < text.index("| signing.ethSign"))

    def test_the_file_for_ci_counts_only_a_pass_as_passed(self):
        self.write()
        suite = ElementTree.parse(self.folder / "junit.xml").getroot()
        self.assertEqual({name: suite.get(name) for name in ("tests", "failures", "errors", "skipped")}, {"tests": "5", "failures": "4", "errors": "0", "skipped": "0"})
        for outcome in set(report.ORDER) - {"passed"}:
            self.assertIn(outcome, report.JUNIT)

    def test_a_character_that_xml_cannot_write_is_left_out(self):
        text = report.junit("T", [report.Case("a", "p", "failed", "color \x1b[31m")])
        self.assertEqual(ElementTree.fromstring(text.split("\n", 1)[1])[0][0].get("message"), "Failed: color [31m")


class SecondTryTests(unittest.TestCase):
    """Only a read gets one, because it changes nothing."""

    def run_again(self, outcomes, reason="no", second="passed", suite="full"):
        cases = [report.Case(id, "p", outcome, reason) for id, outcome in outcomes.items()]
        session = mock.Mock(spec=AppSession, options=options(suite))
        session.run.side_effect = lambda flows: mock.Mock(
            records=[{"useCaseID": Path(flow).stem, "outcome": second, "reason": "again", "duration": 1} for flow in flows],
            errors={Path(flow).stem: None if second == "passed" else "x" for flow in flows},
        )
        with mock.patch("builtins.print"), mock.patch.object(sanity.time, "sleep") as self.sleep:
            return sanity.run_again(cases, Spec(), session), session

    def test_a_read_that_passes_then_is_flaky_and_not_passed(self):
        (case,), _ = self.run_again({"api.getBalances": "failed"})
        self.assertEqual((case.outcome, case.attempts, case.reason), ("flaky", 2, "Passed on the second try. First: no"))

    def test_a_read_that_fails_twice_failed(self):
        (case,), _ = self.run_again({"api.getBalances": "blocked"}, second="failed")
        self.assertEqual((case.outcome, case.attempts, case.reason), ("failed", 2, "again"))

    def test_what_changes_something_or_crashed_runs_once(self):
        cases, session = self.run_again({"send.asset": "failed", "api.getBalances": "crashed", "api.getTransactions": "notRun", "signing.ethSign": "passed"})
        session.run.assert_not_called()
        self.assertEqual([case.attempts for case in cases], [1] * 4)

    def test_a_drill_runs_once(self):
        _, session = self.run_again({"qa.drill.brokenCall": "failed"}, suite="selftest")
        session.run.assert_not_called()

    def test_it_waits_after_too_many_requests(self):
        self.run_again({"api.getBalances": "blocked"}, reason="429 - Too many requests")
        self.sleep.assert_called_once_with(sanity.SLOW_DOWN)
        self.run_again({"api.getBalances": "blocked"})
        self.sleep.assert_not_called()


class ReleaseTests(unittest.TestCase):
    def test_a_run_is_compared_with_the_newest_release_of_its_platform(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            self.assertIsNone(releases.last("ios", root / "releases"))
            for number, (version, step, outcome) in enumerate([("9.0.0", "full", "failed"), ("8.2.0", "full", "passed"), ("8.2.0", "smoke", "blocked")]):
                run = root / str(number)
                run.mkdir()
                (run / "report.json").write_text(json.dumps({"cases": [{"part": step, "id": "a", "outcome": outcome}]}))
                kept = releases.keep(run, version, "ios", step, root / "releases")
                # 9.0.0 was checked last.
                modified = 2 if version == "9.0.0" else 1
                os.utime(kept / "report.json", (modified, modified))
            self.assertEqual(releases.last("ios", root / "releases"), {("full", "a"): "failed"})
            self.assertIsNone(releases.last("android", root / "releases"))


if __name__ == "__main__":
    unittest.main()
