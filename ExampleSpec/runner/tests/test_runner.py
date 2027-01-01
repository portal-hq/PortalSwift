# Created by Ahmed Ragab
"""Tests for the scripts themselves:

    python3 -m unittest discover ExampleSpec/runner/tests
"""

import copy
import itertools
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import devices
import generate_flows
import maestro
import report
import samples
import sanity
from app_session import AppSession
from spec import Part, Spec


def record(id, outcome="passed", reason=None):
    return {"useCaseID": id, "outcome": outcome, "reason": reason, "duration": 1.5}


class JudgeTests(unittest.TestCase):
    def test_a_case_passes_only_if_the_app_and_the_test_agree(self):
        self.assertEqual(report.judge("a", "", record("a"), None).outcome, "passed")
        disagreement = report.judge("a", "", record("a"), "not visible")
        self.assertEqual((disagreement.outcome, disagreement.reason), ("failed", "The run passed, but the test didn't: not visible"))

    def test_the_app_says_how_a_run_failed(self):
        for outcome in ["failed", "blocked", "crashed", "notRun", "stopped"]:
            case = report.judge("a", "", record("a", outcome, "because"), "not visible")
            self.assertEqual((case.outcome, case.reason), (outcome, "because"))

    def test_a_case_without_a_record_never_passes(self):
        self.assertEqual(report.judge("a", "", None, None).outcome, "failed")

    def test_a_flow_that_did_not_run_never_passes(self):
        cases = report.judge_alone(["a", "b"], "", [record("a"), record("b")], {"a": None})
        self.assertEqual([case.outcome for case in cases], ["passed", "failed"])

    def test_a_journey_ends_at_the_first_case_that_does_not_pass(self):
        records = [record("a"), record("b", "failed", "no")]
        cases = report.judge_journey(["a", "b", "a"], "", records, "b.passed is not visible")
        self.assertEqual([case.outcome for case in cases], ["passed", "failed", "notRun"])
        self.assertEqual([case.reason for case in cases], ["", "no", "b didn't pass"])

    def test_a_journey_matches_a_repeated_case_with_its_own_record(self):
        cases = report.judge_journey(["a", "b", "a"], "", [record("a"), record("b"), record("a", "failed", "second")], "x")
        self.assertEqual([case.outcome for case in cases], ["passed", "passed", "failed"])

    def test_a_journey_that_broke_between_two_cases_fails(self):
        self.assertEqual([c.outcome for c in report.judge_journey(["a", "b"], "", [record("a")], "x")], ["passed", "failed"])
        self.assertEqual([c.outcome for c in report.judge_journey(["a"], "", [record("a")], "x")], ["failed"])

    def test_the_report_starts_with_what_went_wrong(self):
        text = report.markdown("T", [report.Case("a", "p", "passed"), report.Case("b", "p", "failed", "x | y")], [("SDK", "9")])
        self.assertIn("**1 passed, 1 failed**", text)
        self.assertLess(text.index("## Failed"), text.index("## Passed"))
        self.assertIn("x \\| y", text)


class MaestroTests(unittest.TestCase):
    def test_reads_the_result_of_each_flow(self):
        self.assertEqual(maestro.result("[Passed] wallet.create (8s)\n"), ("wallet.create", None))
        self.assertEqual(maestro.result("[Passed] journey-smoke (1m 8s)"), ("journey-smoke", None))
        self.assertEqual(maestro.result("[Passed] journey-J15 (1m)"), ("journey-J15", None))
        self.assertEqual(maestro.result("[Failed] journey-B1 (2m) (x)"), ("journey-B1", "x"))
        self.assertEqual(maestro.result("[Failed] a (20s) (Assertion is false: id: x (y))"), ("a", "Assertion is false: id: x (y)"))
        self.assertEqual(maestro.result("[Failed] a (20s)"), ("a", "The test failed"))
        self.assertIsNone(maestro.result("Waiting for flows to complete..."))


class SpecTests(unittest.TestCase):
    def setUp(self):
        self.spec = Spec()

    def test_the_catalog_has_no_mistakes(self):
        self.assertEqual(self.spec.problems(), [])

    def test_the_flows_are_up_to_date(self):
        self.assertEqual(generate_flows.outdated(self.spec), [])

    def test_a_mistake_in_the_catalog_is_found(self):
        def problems(change):
            spec = copy.deepcopy(self.spec)
            change(spec.catalog["useCases"][0], spec.catalog)
            return " ".join(spec.problems())

        self.assertIn("no field named chekcs", problems(lambda use_case, _: use_case.update(chekcs=[])))
        self.assertIn("title is missing", problems(lambda use_case, _: use_case.pop("title")))
        self.assertIn("'isNice' is not one of", problems(lambda use_case, _: use_case["checks"][0].update(type="isNice")))
        self.assertIn("wrong format", problems(lambda use_case, _: use_case.update(requires=["singedIn"])))
        self.assertIn("no group nowhere", problems(lambda use_case, _: use_case.update(group="nowhere")))
        self.assertIn("no use case x.y", problems(lambda _, catalog: catalog["journeys"][0]["useCases"].append("x.y")))

    def test_quick_is_split_between_its_users(self):
        for platform in devices.DEVICES:
            normal, smart, read = self.spec.parts("quick", platform)
            self.assertEqual((normal.account, smart.account), ("normal", "smart"))
            self.assertEqual((normal.role, read.role), (None, "read"))
            self.assertIn("api.getTransactions", [use_case["id"] for use_case in read.use_cases])
            self.assertEqual([part.use_cases[0]["id"] for part in (normal, smart)], ["wallet.create"] * 2)
            self.assertIn("signing.signUserOperation", [use_case["id"] for use_case in smart.use_cases])

    def test_a_user_that_spends_is_funded_right_after_its_wallet_is_created(self):
        normal = next(part for part in self.spec.parts("full", "ios") if part.title == "Normal account")
        ids = [use_case["id"] for use_case in normal.use_cases]
        self.assertEqual(ids[:2], ["wallet.create", "send.fundWallet"])
        self.assertEqual(len(ids), len(set(ids)))
        self.assertIn("signing.ethSign", ids, "Full runs all that Quick does")

    def test_some_use_cases_can_run_alone(self):
        (part,) = self.spec.parts("full", "ios", ["send.asset"])
        self.assertEqual([use_case["id"] for use_case in part.use_cases], ["wallet.create", "send.fundWallet", "send.asset"])
        groups = {use_case["group"] for part in self.spec.parts("full", "ios", ["signing"]) for use_case in part.use_cases}
        self.assertEqual(groups, {"wallet", "signing"})

    def test_a_suite_refuses_a_name_that_it_has_nothing_for(self):
        def missing(suite, *only):
            return sanity.missing_from(suite, "ios", only, self.spec)

        self.assertEqual(missing("quick", "J3", "signing"), ["J3 (only in full)"])
        self.assertEqual(missing("full", "lifi.tradeAsset"), ["lifi.tradeAsset (only in mainnet)"])
        self.assertEqual(missing("quick", "blockaid.scanTronTx"), ["blockaid.scanTronTx (not on ios)"])
        self.assertEqual(missing("full", "J3", "send", "wallet.create"), [])

    def test_a_run_without_a_case_is_not_a_success(self):
        self.assertEqual(sanity.exit_code([]), 1)

    def test_no_suite_spends_real_funds_by_itself(self):
        journeys = {id: journey["suites"] for journey in self.spec.catalog["journeys"] for id in journey["useCases"]}
        for use_case in self.spec.use_cases.values():
            if use_case["risk"] == "mainnet":
                self.assertLessEqual(set(use_case["suites"]) | set(journeys.get(use_case["id"], [])), {"mainnet", "onDemand"}, use_case["id"])

    def test_picking_a_group_leaves_out_what_spends_real_funds(self):
        for platform in devices.DEVICES:
            picked = [u for part in self.spec.parts("full", platform, ["lifi", "zeroX", "zeroX.trade"]) for u in part.use_cases]
            self.assertIn("lifi.getQuote", [use_case["id"] for use_case in picked])
            self.assertNotIn("mainnet", [use_case["risk"] for use_case in picked])

    def test_a_group_brings_the_journeys_of_what_cannot_run_alone(self):
        parts = self.spec.parts("full", "ios", ["agg"])
        self.assertEqual([part.journey for part in parts if part.journey], ["J1", "J17"])
        alone = [u["id"] for part in parts if not part.journey for u in part.use_cases]
        self.assertEqual(alone, ["wallet.create", "agg.listEvents", "agg.search"])
        # A use case that is named runs alone.
        self.assertEqual([part.journey for part in self.spec.parts("full", "ios", ["agg.connect"])], [None])

    def test_a_journey_runs_only_where_its_cases_exist(self):
        journeys = {platform: {part.journey for part in self.spec.parts("assisted", platform)} for platform in devices.DEVICES}
        self.assertLessEqual({"B5", "B6"}, journeys["ios"] - journeys["android"], "iCloud")
        self.assertLessEqual({"E1", "E2"}, journeys["android"] - journeys["ios"], "Eject with a passkey")

    def test_the_backup_journeys_mix_every_pair_of_settings(self):
        for platform in devices.DEVICES:
            parts = self.spec.parts("full", platform) + self.spec.parts("assisted", platform)
            mixes = [part.settings | {"smart": part.account == "smart"} for part in parts if part.settings]
            for one, other in itertools.combinations(mixes[0], 2):
                self.assertEqual(len({(mix[one], mix[other]) for mix in mixes}), 4, f"{one} and {other} on {platform}")

    def test_a_journey_finds_the_next_group_in_the_right_direction(self):
        """Home stays where it was left, and Backup is above the QA lab. So it goes to the top and then down."""
        steps = generate_flows.flows(self.spec)["journeys/B1.yaml"].splitlines()
        lab, last = steps.index('- tapOn: { id: "group.qa" }'), len(steps) - steps[::-1].index('- tapOn: { id: "group.backup" }') - 1
        to_the_top = '- scrollUntilVisible: { element: { id: "home.search" }, direction: UP }'
        self.assertIn(to_the_top, steps[lab:last])
        self.assertEqual(steps[last - 1], '- scrollUntilVisible: { element: { id: "group.backup" }, direction: DOWN }')
        self.assertNotIn(to_the_top, steps[lab - 2 : lab])

    def test_a_use_case_that_waits_for_a_person_gets_its_tap(self):
        flow = generate_flows.flows(self.spec)["qa/qa.approval.reject.yaml"]
        run, answer, done = (flow.index(id) for id in ("qa.approval.reject.run", 'tapOn: { id: "sheet.sign.reject" }', ".done"))
        self.assertLess(run, answer)
        self.assertLess(answer, done)

    def test_a_flow_never_waits_for_an_approval_that_was_saved_on_the_device(self):
        flows = generate_flows.flows(self.spec)
        written = {path: (generate_flows.FLOWS / path).read_text() for path in ("shared/sign-up.yaml", "shared/sign-in.yaml", "tour.yaml")}
        for path, flow in (flows | written).items():
            self.assertEqual(flow.count("launchApp:"), flow.count('pe.askBeforeSigning: "off"'), path)

    def test_a_use_case_that_signs_in_starts_signed_out(self):
        (part,) = self.spec.parts("full", "ios", ["clientAuth.cancelSignIn"])
        self.assertEqual((part.account, part.needs_user, [u["id"] for u in part.use_cases]), ("none", False, ["clientAuth.cancelSignIn"]))
        journey = self.spec.parts("assisted", "ios", ["J12"])[0]
        self.assertFalse(journey.needs_user)
        flow = generate_flows.flows(self.spec)["journeys/J12.yaml"]
        self.assertIn("skip-sign-in.yaml", flow)
        self.assertNotIn("sign-up.yaml", flow)

    def test_what_only_needs_the_keys_of_the_app_needs_no_user(self):
        (part,) = self.spec.parts("full", "ios", ["clientAuth.getMethods"])
        self.assertEqual((part.needs_user, part.needs_settings, len(part.use_cases)), (False, True, 1))

    def test_the_drills_need_no_user(self):
        for platform in devices.DEVICES:
            (part,) = self.spec.parts("selftest", platform)
            self.assertFalse(part.needs_user or part.needs_settings)
            self.assertEqual({use_case["id"] for use_case in part.use_cases}, set(sanity.DRILLS))


class PartsTests(unittest.TestCase):
    PARTS = [Part(name, "normal", [{"id": f"{name}.case"}]) for name in ("a", "b", "c")]

    @staticmethod
    def run_all_but(broken):
        def run(part):
            if part.title == broken:
                raise maestro.MaestroError("Maestro ran no flow:\nits last lines")
            return [report.Case(use_case["id"], part.title, "passed") for use_case in part.use_cases]

        return run

    def test_the_others_run_when_maestro_breaks_in_one(self):
        cases = sanity.run_parts(self.PARTS, self.run_all_but("b"))
        self.assertEqual([case.outcome for case in cases], ["passed", "notRun", "passed"])
        self.assertEqual(cases[1].reason, "Maestro ran no flow")
        self.assertNotEqual(sanity.exit_code(cases), 0)

    def test_nothing_goes_on_when_maestro_never_worked(self):
        with self.assertRaises(maestro.MaestroError):
            sanity.run_parts(self.PARTS, self.run_all_but("a"))


class SettingsTests(unittest.TestCase):
    def test_a_journey_wins_over_the_command_line(self):
        options = mock.Mock(enclave=True, presignatures=True, pre_generated_wallet=True, only=[])
        session = AppSession(mock.MagicMock(platform="ios"), options, "name", "pass", settings={"enclave": False})
        with mock.patch.object(maestro, "run", return_value={}) as run:
            session.run(["journeys/B1.yaml"])
        values = run.call_args.args[2]
        self.assertEqual((values["ENCLAVE"], values["PRESIGNATURES"]), ("off", "on"))

    def test_the_report_shows_both_values_of_a_setting(self):
        def case(enclave):
            config = {"options": {"useEnclave": enclave, "usePresignatures": False}}
            return mock.Mock(record={"config": config})

        facts = dict(sanity.facts([case(True), case(False)], mock.Mock(), 1))
        self.assertEqual((facts["Enclave"], facts["Presignatures"]), ("off and on", "off"))


class SampleTests(unittest.TestCase):
    def test_a_sample_is_short_but_keeps_what_is_checked(self):
        big = {f"field{number}": number for number in range(20)}
        result = {"items": [{"id": "c" + "a1" * 12}, {"id": "second"}], "big": big}
        sample = samples.shortened(result, {"big.field15"})
        self.assertEqual(sample["items"], [{"id": "id"}])
        self.assertEqual(sample["big"], {"field0": 0, "field1": 1, "field2": 2, "field15": 15})

    def test_the_other_platform_only_adds_its_own_fields(self):
        old = {"hash": "0x1", "items": [{"a": 1}], "empty": None}
        new = {"hash": "0x2", "items": [{"a": 2, "b": 3}], "empty": 4, "more": 5}
        self.assertEqual(samples.merged(old, new), {"hash": "0x1", "items": [{"a": 1, "b": 3}], "empty": 4, "more": 5})


class DeviceTests(unittest.TestCase):
    """The Android commands, without an emulator."""

    def emulator(self, answers):
        device = devices.AndroidEmulator.__new__(devices.AndroidEmulator)
        device.name, device.id = "clean-android", "emulator-5554"
        patch = mock.patch.object(devices, "output_of", lambda *command: answers(command[1:]))
        patch.start()
        self.addCleanup(patch.stop)
        return device

    def test_an_emulator_is_found_by_its_name_and_a_phone_is_never_used(self):
        def answers(command):
            if command == ("devices",):
                return "List of devices attached\nR5CT1234\tdevice\nemulator-5554\tdevice\nemulator-5556\tdevice\n"
            self.assertNotIn("R5CT1234", command)
            return {"emulator-5554": "Pixel_9\nOK\n", "emulator-5556": "clean-android\nOK\n"}[command[1]]

        self.assertEqual(self.emulator(answers)._running(), "emulator-5556")

    def test_a_script_drives_the_app_of_its_own_repository(self):
        self.assertEqual(devices.OWN_PLATFORM, "ios" if Path(devices.__file__).resolve().parents[1].name == "ExampleSpec" else "android")

    def test_a_clock_that_is_off_is_reported(self):
        device = self.emulator(lambda _: "1000\n")
        with self.assertRaisesRegex(devices.DeviceError, "s off"):
            device._check_clock()

    def test_reads_the_runs_since_a_time_and_skips_a_line_that_was_cut_off(self):
        device = self.emulator(lambda _: "")
        saved = {
            "Runs/runs.jsonl": '{"startedAt":"2026-01-01T00:00:00.000Z"}\n{"startedAt":"2026-01-02T00:00:00.000Z"}\n{"star',
            "Runs/started.jsonl": '{"startedAt":"2026-01-03T00:00:00.000Z"}\n',
        }
        device._saved = lambda file: devices.lines_of(saved[file])
        self.assertEqual([run["startedAt"][8:10] for run in device.runs("2026-01-01T12:00:00.000Z")], ["02", "03"])

    def test_maestro_needs_android_7(self):
        for version, runs in (("23\r\n", False), ("24\n", True), ("36\n", True)):
            self.assertEqual(self.emulator(lambda _, version=version: version).runs_maestro, runs)

    def test_the_files_of_a_release_build_are_read_as_root(self):
        """Android 6 says that it isn't allowed, and still ends with 0."""
        asked = []

        def answers(command):
            asked.append(command[-1])
            if command[-1].startswith("run-as"):
                return "run-as: Package 'io.portal.android.app' is not debuggable\r\nno\r\n"
            return '{"a": 1}\r\n' if command[-1].startswith("cd /data/data/") else ""

        self.assertEqual(self.emulator(answers)._saved("Runs/runs.jsonl"), [{"a": 1}])
        self.assertIn("root", asked)

    def test_the_files_of_a_debug_build_need_no_root(self):
        asked = []

        def answers(command):
            asked.append(command[-1])
            return "yes\n" if "echo yes" in command[-1] else '{"a": 1}\n'

        self.assertEqual(self.emulator(answers)._saved("Runs/runs.jsonl"), [{"a": 1}])
        self.assertNotIn("root", asked)

    def test_an_element_is_tapped_in_its_middle(self):
        page = '<node resource-id="" bounds="[0,0][9,9]"/><node index="0" resource-id="sanity.start" class="b" bounds="[42,1764][1038,1794]"/>'
        self.assertEqual(self.emulator(lambda _: page).on_screen(), {"sanity.start": (540, 1779)})

    def test_an_app_that_did_not_open_is_an_error(self):
        device = self.emulator(lambda command: "Error: Activity class {x} does not exist." if "am start" in command[-1] else "")
        with self.assertRaisesRegex(devices.DeviceError, "does not exist"):
            device.open({"pe.open": "sanity"})

    def test_a_crash_of_another_app_is_not_copied(self):
        with tempfile.TemporaryDirectory() as folder:
            self.emulator(lambda _: "FATAL EXCEPTION in com.other").copy_crash_reports(0, Path(folder))
            self.assertEqual(list(Path(folder).iterdir()), [])
            self.emulator(lambda _: "FATAL EXCEPTION in io.portal.android.app").copy_crash_reports(0, Path(folder))
            self.assertEqual([file.name for file in Path(folder).iterdir()], ["crash.txt"])


if __name__ == "__main__":
    unittest.main()
