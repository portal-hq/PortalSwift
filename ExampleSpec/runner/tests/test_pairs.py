# Created by Ahmed Ragab
"""Tests for the journeys of two users."""

import json
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import pairs
from app_session import AppSession, Result
from spec import Spec

NAMES = {"owner": "olivia", "delegate": "dan"}
ADDRESSES = {name: json.dumps({"addresses": {"eip155": f"0x-{name}", "solana": f"sol-{name}"}}) for name in NAMES.values()}


class PairTests(unittest.TestCase):
    def run_journey(self, id, fails=None):
        """Runs a journey in which every use case passes, except `fails`."""
        ran = []

        def run(session, flows, **more):
            ran.append((session.username, [Path(flow).stem for flow in flows], more.get("INPUTS")))
            ids = [Path(flow).stem for flow in flows if not flow.startswith("shared/")]
            records = [
                {"useCaseID": id, "outcome": "failed" if id == fails else "passed", "reason": "no", "duration": 1, "json": ADDRESSES[session.username]}
                for id in ids
            ]
            session.records += records
            return Result(records, {id: "not visible" if id == fails else None for id in ids})

        part = next(part for part in Spec().parts("full", "ios") if part.journey == id)
        with mock.patch.object(AppSession, "run", run):
            cases, self.stayed = pairs.run(part, NAMES, Spec(), mock.Mock(), mock.Mock(), "pass", Path("/tmp"))
            return cases, ran

    def test_the_users_take_turns_and_know_each_other(self):
        cases, ran = self.run_journey("J4")
        self.assertEqual({case.outcome for case in cases}, {"passed"})
        self.assertEqual([user for user, _, _ in ran], ["dan", "olivia", "olivia", "dan", "olivia", "olivia", "dan"])
        self.assertEqual(ran[3][1], ["sign-in", "delegations.transferFrom.solana"])
        self.assertEqual(ran[3][2], "delegate=sol-dan&owner=sol-olivia")

    def test_the_first_case_that_does_not_pass_ends_it(self):
        cases, ran = self.run_journey("J3", fails="delegations.transferFrom.evm")
        self.assertEqual([case.outcome for case in cases], ["passed"] * 5 + ["failed"] + ["notRun"] * 4)
        self.assertEqual(ran[-3][0], "dan")

    def test_a_delegate_without_a_wallet_leaves_nothing_to_test(self):
        cases, ran = self.run_journey("J3", fails="send.fundWallet")
        self.assertEqual({case.outcome for case in cases}, {"notRun"})
        self.assertIn("send.fundWallet: no", cases[0].reason)
        self.assertEqual([flows[-1] for _, flows, _ in ran], ["wallet.state", "send.returnFunds"])

    def test_both_users_give_back_what_is_left(self):
        for fails in (None, "delegations.transferFrom.evm"):
            _, ran = self.run_journey("J3", fails)
            self.assertEqual([(user, flows) for user, flows, _ in ran[-2:]], [(user, ["sign-in", "send.returnFunds"]) for user in ("olivia", "dan")])
            self.assertEqual(self.stayed, [])

    def test_money_that_stays_changes_no_case(self):
        cases, _ = self.run_journey("J3", fails="send.returnFunds")
        self.assertEqual({case.outcome for case in cases}, {"passed"})
        self.assertEqual(self.stayed, ["send.returnFunds: no"] * 2)


if __name__ == "__main__":
    unittest.main()
