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
            return Result(records, {id: "not visible" if id == fails else None for id in ids})

        part = next(part for part in Spec().parts("full", "ios") if part.journey == id)
        with mock.patch.object(AppSession, "run", run):
            return pairs.run(part, NAMES, mock.Mock(), mock.Mock(), "pass", Path("/tmp")), ran

    def test_the_users_take_turns_and_know_each_other(self):
        cases, ran = self.run_journey("J4")
        self.assertEqual({case.outcome for case in cases}, {"passed"})
        self.assertEqual([user for user, _, _ in ran], ["dan", "olivia", "olivia", "dan", "olivia"])
        self.assertEqual(ran[3][1], ["sign-in", "delegations.transferFrom.solana"])
        self.assertEqual(ran[3][2], "delegate=sol-dan&owner=sol-olivia")

    def test_the_first_case_that_does_not_pass_ends_it(self):
        cases, ran = self.run_journey("J3", fails="delegations.transferFrom.evm")
        self.assertEqual([case.outcome for case in cases], ["passed"] * 5 + ["failed"] + ["notRun"] * 4)
        self.assertEqual(ran[-1][0], "dan")

    def test_a_delegate_without_a_wallet_leaves_nothing_to_test(self):
        cases, ran = self.run_journey("J3", fails="send.fundWallet")
        self.assertEqual({case.outcome for case in cases}, {"notRun"})
        self.assertIn("send.fundWallet: no", cases[0].reason)
        self.assertEqual(len(ran), 1)


if __name__ == "__main__":
    unittest.main()
