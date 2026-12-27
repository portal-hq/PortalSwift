# Created by Ahmed Ragab
"""Tests for the scripts themselves:

    python3 -m unittest discover ExampleSpec/runner/tests
"""

import copy
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import generate_flows
import maestro
import report
import sanity
from spec import Spec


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

    def test_quick_is_split_between_two_users(self):
        normal, smart = self.spec.parts("quick", "ios")
        self.assertEqual((normal.account, smart.account), ("normal", "smart"))
        self.assertEqual([part.use_cases[0]["id"] for part in (normal, smart)], ["wallet.create"] * 2)
        self.assertEqual(smart.use_cases[-1]["id"], "signing.signUserOperation")

    def test_the_drills_need_no_user(self):
        (part,) = self.spec.parts("selftest", "ios")
        self.assertFalse(part.needs_user)
        self.assertEqual({use_case["id"] for use_case in part.use_cases}, set(sanity.DRILLS))


if __name__ == "__main__":
    unittest.main()
