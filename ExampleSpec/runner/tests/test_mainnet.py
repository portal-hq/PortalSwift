# Created by Ahmed Ragab
"""Tests for the suite that spends real funds. Nothing here talks to a device."""

import json
import re
import sys
import unittest
from decimal import Decimal
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import generate_flows
import mainnet
import maestro
import sanity
from app_session import AppSession, Result
from spec import FOLDER, Spec, fields_of

ADDRESS = "0xAbc"
USER = {
    "role": "mainnet", "platform": "ios", "environment": "staging", "backupMode": "portal", "username": "mia", "password": "pass",
    "addresses": {"eip155": ADDRESS}, "devices": ["here"],
}
RICH = {"MON": "9", "WMON": "50", "USDC": "50", "ETH": "1"}


class MainnetTests(unittest.TestCase):
    def setUp(self):
        self.spec = Spec()

    def run_suite(self, only=(), user=USER, balances=RICH, fails=None, address=ADDRESS, unreadable_after=None):
        """The outcomes, the facts, and each flow that ran with its inputs. Every use case returns its sample."""
        ran = []

        def run(session, flows, INPUTS=""):
            ids = [Path(flow).stem for flow in flows if not flow.startswith("shared/")]
            ran.extend((flow, INPUTS) for flow in flows)
            reads = sum("api.getAssets.evm" in flow for flow, _ in ran)
            records = []
            for id in ids:
                value = json.loads((FOLDER / "samples" / f"{id}.json").read_text())
                if id == "wallet.state":
                    value["addresses"] = {"eip155": address}
                if id == "api.getAssets.evm":
                    # Each read finds a little less.
                    held = [{"symbol": symbol, "balance": str(Decimal(amount) - Decimal(reads) / 100)} for symbol, amount in balances.items()]
                    value = {"nativeBalance": held[0], "tokenBalances": held[1:]}
                is_bad = id == fails or id == "api.getAssets.evm" and unreadable_after is not None and reads > unreadable_after
                records.append({"useCaseID": id, "outcome": "failed" if is_bad else "passed", "reason": "no", "duration": 1, "json": json.dumps(value)})
            return Result(records, {id: None for id in ids})

        parts = self.spec.parts("mainnet", "ios", only)
        options = mock.Mock(platform="ios", environment="staging", backup_mode="portal")
        with mock.patch.object(AppSession, "run", run), mock.patch.object(mainnet.TestUsers, "find", return_value=user), mock.patch("time.sleep"):
            cases, facts = mainnet.run(parts, self.spec, mock.Mock(lasting_id="here"), options, Path("/tmp"))
        return cases, dict(facts), ran

    def test_only_the_mainnet_user_runs_it(self):
        for platform in ("ios", "android"):
            for only in ((), ("borrow", "lifi", "agg"), ("lifi.getQuote", "zeroX.trade")):
                parts = self.spec.parts("mainnet", platform, only)
                self.assertEqual({part.role for part in parts}, {"mainnet"})
                self.assertNotIn("wallet.create", [use_case["id"] for part in parts for use_case in part.use_cases])
        self.assertEqual([part.journey for part in self.spec.parts("mainnet", "ios", ["zeroX.trade"])], ["J11"])

    def test_without_that_user_nothing_runs(self):
        cases, facts, ran = self.run_suite(user=None)
        self.assertEqual(({case.outcome for case in cases}, facts, ran), ({"notRun"}, {}, []))
        self.assertIn("There is no mainnet user", cases[0].reason)

    def test_another_wallet_spends_nothing(self):
        cases, _, ran = self.run_suite(address="0xdef")
        self.assertEqual({case.outcome for case in cases}, {"notRun"})
        self.assertFalse([flow for flow, _ in ran if flow.startswith("mainnet/")])

    def test_it_has_to_be_asked_for(self):
        for arguments in (["--suite", "mainnet"], ["--suite", "full", "--spend-real-funds"]):
            with mock.patch.object(sys, "argv", ["sanity.py", *arguments]), mock.patch("sys.stderr"), self.assertRaises(SystemExit):
                sanity.main()

    def test_nothing_else_reaches_its_flows(self):
        for spends in (False, None, "yes"):
            session = AppSession(mock.Mock(), mock.Mock(spend_real_funds=spends), "mia", "pass")
            with mock.patch.object(maestro, "run") as run, self.assertRaises(maestro.MaestroError):
                session.run(["shared/sign-in.yaml", "mainnet/lifi.tradeAsset.yaml"])
            run.assert_not_called()
        for path, text in generate_flows.flows(self.spec).items():
            self.assertEqual("sheet.confirm.send" in text, path.startswith("mainnet/"), path)
            self.assertNotIn("mainnet/", text)
        for suite in ("smoke", "quick", "full", "assisted", "selftest"):
            for only in ((), tuple(self.spec.groups()), tuple(self.spec.use_cases)):
                risks = {use_case["risk"] for part in self.spec.parts(suite, "ios", only) for use_case in part.use_cases}
                self.assertNotIn("mainnet", risks, suite)

    def test_a_journey_hands_results_on(self):
        cases, facts, ran = self.run_suite(["borrow", "perps", "lifi"])
        self.assertEqual({case.outcome for case in cases}, {"passed"})
        market = json.loads((FOLDER / "samples/borrow.getMarket.json").read_text())["id"]
        repaid = next(inputs for flow, inputs in ran if "action=repay" in inputs)
        self.assertIn(market, repaid)
        self.assertFalse([inputs for _, inputs in ran if "%24%7B" in inputs], "Every ${…} is filled in")
        self.assertIn("MON on eip155:143", facts["Spent"])

    def test_every_input_of_a_step_exists(self):
        for journey in self.spec.catalog["journeys"]:
            for id, step in zip(journey["useCases"], journey.get("steps", [])):
                self.assertLessEqual(step.get("inputs", {}).keys(), {field["name"] for field in fields_of(self.spec.use_cases[id])}, id)

    def test_every_journey_says_what_it_needs(self):
        for environment in ("staging", "production"):
            funds = json.loads((FOLDER / "data" / f"{environment}.json").read_text())["MAINNET_FUNDS"]
            self.assertLessEqual({part.journey for part in self.spec.parts("mainnet", "ios") if part.journey}, funds.keys())
            self.assertLessEqual(funds.keys(), self.spec.use_cases.keys() | {journey["id"] for journey in self.spec.catalog["journeys"]})

    def test_too_little_money_ends_a_journey_before_it_starts(self):
        cases, _, ran = self.run_suite(["borrow", "zeroX"], balances=RICH | {"WMON": "2"})
        reasons = {case.part: case.reason for case in cases if case.outcome == "notRun"}
        self.assertEqual(list(reasons), ["J9 Borrow with real funds"])
        self.assertRegex(reasons["J9 Borrow with real funds"], r"has 1\.9\d WMON on eip155:143, and this needs 30")
        self.assertFalse([flow for flow, _ in ran if "borrow." in flow])

    def test_nothing_is_sent_after_a_failure(self):
        cases, _, ran = self.run_suite(["borrow"], fails="borrow.anyAction")
        self.assertEqual([case.outcome for case in cases[:3]], ["passed", "failed", "notRun"])
        self.assertEqual(len([flow for flow, _ in ran if flow.startswith("mainnet/borrow")]), 1)

    def test_a_balance_that_cannot_be_read_stops_everything(self):
        cases, facts, ran = self.run_suite(["borrow", "lifi"], unreadable_after=1)
        self.assertEqual({case.outcome for case in cases if case.part.startswith("J9")}, {"passed"})
        self.assertEqual({case.outcome for case in cases if not case.part.startswith("J9")}, {"notRun"})
        self.assertNotIn("Spent", facts)
        self.assertFalse([flow for flow, _ in ran if "lifi" in flow])


if __name__ == "__main__":
    unittest.main()
