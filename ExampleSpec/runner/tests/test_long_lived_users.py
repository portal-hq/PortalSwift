# Created by Ahmed Ragab
"""Tests for the long-lived test users: the file they are in, the protection of their devices, and the
money they send to the users of a run."""

import json
import stat
import sys
import tempfile
import unittest
from argparse import Namespace
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import devices
import faucet
import maestro
import sanity
import setup_users
import treasury
from app_session import AppSession, Result
from spec import FOLDER, Part, Spec
from test_users import TestUsers, describe

BITCOIN = "bip122:000000000933ea01ad0ee984209779ba-p2wpkh"
OPTIONS = Namespace(
    platform="ios", environment="staging", backup_mode="portal", enclave=False, presignatures=False, pre_generated_wallet=True,
    suite="full", only=None,
)


def user(role="treasury", **more):
    return {"role": role, "platform": "ios", "environment": "staging", "backupMode": "portal", "username": f"name-of-{role}",
            "password": "pass", "addresses": {}, "devices": []} | more


def device(id="phone-1"):
    return mock.Mock(id=id, lasting_id=id, app_id="app", platform="ios", **{"last_error.return_value": None, "runs.return_value": []})


def passed(id, result=None):
    return {"useCaseID": id, "outcome": "passed", "reason": None, "duration": 1, "json": json.dumps(result or {})}


class UserFileTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.file = Path(folder.name) / "test-users.local.json"

    def test_each_platform_and_backup_mode_has_its_own_user(self):
        users = TestUsers(self.file)
        users.save(user(), {"id": "phone-1"})
        self.assertEqual(users.find("treasury", "ios", "staging", "portal")["username"], "name-of-treasury")
        for other in [("read", "ios", "staging", "portal"), ("treasury", "android", "staging", "portal"), ("treasury", "ios", "staging", "self")]:
            self.assertIsNone(users.find(*other))

    def test_two_setups_at_once_keep_both_users(self):
        first, second = TestUsers(self.file), TestUsers(self.file)
        first.save(user("read"), {"id": "phone-1"})
        second.save(user("treasury"), {"id": "phone-2"})
        saved = TestUsers(self.file)
        self.assertEqual([len(saved.users), len(saved.devices)], [2, 2])

    def test_only_the_owner_can_read_the_file_and_a_link_to_it_stays(self):
        TestUsers(self.file).save(user(), {"id": "phone-1"})
        link = self.file.with_name("link.json")
        link.symlink_to(self.file)
        TestUsers(link).save(user("read"), {"id": "phone-1"})
        self.assertTrue(link.is_symlink())
        self.assertEqual(stat.S_IMODE(self.file.stat().st_mode), 0o600)
        self.assertEqual(len(TestUsers(self.file).users), 2)

    def test_the_example_has_the_fields_of_a_real_entry(self):
        example = json.loads((FOLDER / "test-users.example.json").read_text())
        self.assertEqual(set(example["users"][0]), set(setup_users.new_user("read", OPTIONS)))
        record = {"config": {"device": {"model": "m", "osVersion": "1"}}}
        self.assertEqual(set(example["devices"][0]), set(setup_users.facts_of(device(), record)))

    def test_no_output_names_a_user(self):
        self.assertNotIn("name-of", describe(user()))
        values = {"USERNAME": "name-of-read", "PASSWORD": "pass"}
        self.assertNotIn("name-of", maestro.without_names("typed name-of-read", values))


class ProtectionTests(unittest.TestCase):
    def uninstall(self, kept):
        phone = object.__new__(devices.IOSSimulator)
        phone.id = phone.lasting_id = phone.name = "phone-1"
        users = mock.Mock(**{"with_wallet_on.return_value": kept})
        with mock.patch.object(devices, "TestUsers", return_value=users), mock.patch.object(devices, "output_of") as command:
            phone.uninstall()
        return command

    def test_a_device_with_a_wallet_that_matters_keeps_its_app(self):
        with self.assertRaisesRegex(devices.DeviceError, "the treasury user"):
            self.uninstall([user()])

    def test_any_other_device_may_lose_it(self):
        self.uninstall([]).assert_called_once()

    def test_a_wallet_is_looked_up_by_the_id_that_stays(self):
        users = TestUsers(Path("/no/such/file"))
        users.users = [user(devices=["phone-1"])]
        self.assertEqual(len(users.with_wallet_on(device("phone-1"))), 1)
        self.assertEqual(users.with_wallet_on(device("phone-2")), [])


class TreasuryTests(unittest.TestCase):
    needing = {"requires": ["wallet", f"funds:{BITCOIN}"]}

    def test_it_sends_only_what_the_cases_need(self):
        self.assertEqual(list(treasury.sends_for([self.needing], "staging")), [BITCOIN])
        self.assertEqual(treasury.sends_for([{"requires": ["funds:eip155:10143"]}], "staging"), {})

    def hand_over(self, treasury_user, results):
        sends, ran = treasury.sends_for([self.needing], "staging"), []
        users = mock.Mock(**{"find.return_value": treasury_user})

        def run(session, flows, **more):
            ran.append((flows, more))
            return results.pop(0)

        with mock.patch.object(treasury, "TestUsers", return_value=users), mock.patch.object(AppSession, "run", run):
            problems = treasury.hand_over(sends, {"bip122.testnet": "tb1q"}, device(), OPTIONS, Spec().use_cases)
        return problems, ran

    def test_it_sends_to_the_address_of_the_run(self):
        good = Result([], {"sign-in": None})
        problems, ran = self.hand_over(user(devices=["phone-1"]), [good, good])
        self.assertEqual(problems, {})
        self.assertEqual(ran[0][0], ["shared/sign-in.yaml"])
        self.assertIn("to=tb1q&", ran[1][1]["INPUTS"])

    def test_it_recovers_its_wallet_first_on_another_device(self):
        good = Result([], {"sign-in": None})
        self.assertEqual(self.hand_over(user(devices=["phone-2"]), [good, good])[1][0][0], ["shared/sign-in.yaml", "backup/backup.password.recover.yaml"])

    def test_a_send_that_fails_says_why(self):
        broken = Result([{"useCaseID": "send.bitcoin", "outcome": "failed", "reason": "No UTXOs found"}], {})
        problems, _ = self.hand_over(user(devices=["phone-1"]), [Result([], {"sign-in": None}), broken])
        self.assertIn("No UTXOs found", problems[BITCOIN])

    def test_no_treasury_is_a_reason_too(self):
        self.assertIn("There is no treasury user", self.hand_over(None, [])[0][BITCOIN])


class PartTests(unittest.TestCase):
    """How a part with a role, and one that needs the treasury, reach the report."""

    def setUp(self):
        self.spec = Spec()

    def run_part(self, part, results, found=None, problems=None):
        ran = []

        def run(session, flows, **more):
            ran.append((session.username, flows))
            result = results.pop(0)
            if isinstance(result, Exception):
                raise result
            session.records += result.records
            return result

        users = mock.Mock(**{"find.return_value": found})
        with mock.patch.object(sanity, "TestUsers", return_value=users), mock.patch.object(AppSession, "run", run), \
                mock.patch.object(treasury, "hand_over", return_value=problems or {}), mock.patch("builtins.print"):
            self.stayed = []
            return sanity.run_part(part, self.spec, device(), OPTIONS, "pass", Path("/tmp"), self.stayed), ran

    def test_a_missing_role_is_not_run_with_the_way_out(self):
        part = Part("Read user", "normal", [self.spec.use_cases["api.getTransactions"]], role="read")
        cases, ran = self.run_part(part, [])
        self.assertEqual((cases[0].outcome, ran), ("notRun", []))
        self.assertIn("TEST_USERS.md", cases[0].reason)

    def test_the_report_shows_the_role_and_not_the_name(self):
        part = Part("Read user", "normal", [self.spec.use_cases["api.getTransactions"]], role="read")
        result = Result([passed("api.getTransactions")], {"sign-in": None, "api.getTransactions": None})
        cases, ran = self.run_part(part, [result], found=user("read"))
        self.assertEqual((cases[0].outcome, cases[0].user, ran[0][0]), ("passed", "read user", "name-of-read"))
        self.assertEqual(ran[0][1][0], "shared/sign-in.yaml")

    def test_a_case_without_its_money_is_not_run(self):
        part = Part("Normal account", "normal", [self.spec.use_cases[id] for id in ["wallet.create", "send.bitcoin", "signing.personalSign"]])
        first = Result([passed("wallet.create"), passed("wallet.state", {"addresses": {"bip122.testnet": "tb1q"}})],
                       {"sign-up": None, "wallet.create": None, "wallet.state": None})
        rest = Result([passed("signing.personalSign")], {"sign-in": None, "signing.personalSign": None})
        with mock.patch.object(OPTIONS, "only", ["x"]):
            cases, ran = self.run_part(part, [first, rest], problems={BITCOIN: "The treasury is empty"})
        self.assertEqual({case.id: case.outcome for case in cases}, {"wallet.create": "passed", "signing.personalSign": "passed", "send.bitcoin": "notRun"})
        self.assertNotIn("send/send.bitcoin.yaml", ran[1][1])

    def test_a_new_user_gives_back_the_money_of_the_faucet(self):
        for outcome in ("passed", "failed"):
            cases, ran = self.fund_and_return(outcome, Result([passed(faucet.RETURN)], {faucet.RETURN: None}))
            self.assertEqual(([case.outcome for case in cases], self.stayed), ([outcome], []))
            self.assertEqual(ran[-1][1], ["send/send.returnFunds.yaml"])

    def test_money_that_stays_is_a_line_and_not_a_result(self):
        refused = Result([{"useCaseID": faucet.RETURN, "outcome": "failed", "reason": "No gas"}], {})
        for problem, line in ((refused, "send.returnFunds: No gas"), (maestro.MaestroError("It broke\nin line 3"), "It broke")):
            cases, _ = self.fund_and_return("passed", problem)
            self.assertEqual(([case.outcome for case in cases], self.stayed), (["passed"], [f"T: {line}"]))

    def test_nothing_left_is_not_money_that_stayed(self):
        empty = Result([{"useCaseID": faucet.RETURN, "outcome": "notRun", "reason": "No data to check: Returned is empty"}], {faucet.RETURN: "no"})
        self.fund_and_return("passed", empty)
        self.assertEqual(self.stayed, [])

    def test_a_user_who_asked_for_nothing_and_a_long_lived_one_keep_what_they_have(self):
        signs = Part("T", "normal", [self.spec.use_cases["signing.personalSign"]])
        _, ran = self.run_part(signs, [Result([passed("signing.personalSign")], {"sign-up": None, "signing.personalSign": None})])
        self.assertEqual(len(ran), 1)
        _, ran = self.fund_and_return("passed", None, role="read", found=user("read"))
        self.assertEqual(len(ran), 1)

    def fund_and_return(self, outcome, returned, **who):
        part = Part("T", "normal", [self.spec.use_cases["send.fundWallet"]], role=who.get("role"))
        funded = Result([passed("send.fundWallet") | {"outcome": outcome}], {"sign-up": None, "send.fundWallet": None})
        return self.run_part(part, [funded, returned], found=who.get("found"))


if __name__ == "__main__":
    unittest.main()
