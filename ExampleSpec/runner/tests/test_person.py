# Created by Ahmed Ragab
"""Tests for the cases that wait for a person."""

import os
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import maestro
import person
import sanity
from app_session import AppSession, flow_values
from devices import DEVICES
from generate_flows import flows
from spec import Spec

PROMPT = {"id": "backup.passkey.backup", "person": {"does": "Approve the prompt."}}
EMAIL = {"id": "clientAuth.sendMagicLink", "person": {"does": "Type an address.", "types": "email"}}


class PersonTests(unittest.TestCase):
    def test_waits_for_the_person(self):
        stdin = mock.Mock(isatty=lambda: True, readline=lambda: "\n")
        self.assertIsNone(self.ready(stdin, answers=True))
        self.assertEqual(self.ready(stdin, answers=False), person.NOBODY)

    def test_the_person_can_skip_a_case(self):
        self.assertEqual(self.ready(mock.Mock(isatty=lambda: True, readline=lambda: "S\n"), answers=True), "You skipped it")

    def test_without_a_terminal_there_is_nobody(self):
        self.assertEqual(self.ready(mock.Mock(isatty=lambda: False), answers=True), person.NOBODY)

    def test_a_case_that_needs_nobody_does_not_wait(self):
        self.assertIsNone(person.is_ready([{"id": "signing.ethSign"}]))

    def ready(self, stdin, answers):
        with mock.patch.object(person.sys, "stdin", stdin), mock.patch("builtins.print"):
            with mock.patch.object(person.select, "select", return_value=([stdin] if answers else [], [], [])):
                return person.is_ready([PROMPT, PROMPT])

    def test_each_instruction_is_given_once(self):
        self.assertEqual(person.what_to_do([PROMPT, {"id": "x"}, EMAIL, PROMPT]), ["Approve the prompt.", "Type an address."])

    def test_the_email_address_reaches_the_flow_and_never_the_report(self):
        with mock.patch.dict(os.environ, {"SANITY_EMAIL": "me@example.com"}):
            values = person.typed_values([PROMPT, EMAIL])
        self.assertEqual(values, {"EMAIL": "me@example.com"})
        self.assertIn('inputText: "${EMAIL}"', flows(Spec())["journeys/J8.yaml"])
        options = mock.Mock(environment="staging", backup_mode="portal")
        all_values = flow_values(mock.Mock(app_id="a"), options, "", "") | values
        self.assertNotIn("me@example.com", maestro.without_names("typed me@example.com", all_values))

    def test_nobody_there_means_not_run_and_nothing_starts(self):
        spec = Spec()
        with mock.patch.object(person, "is_ready", return_value=person.NOBODY), mock.patch("builtins.print"):
            for platform in DEVICES:
                (journey,) = spec.parts("assisted", platform, ["B9"])
                with mock.patch.object(AppSession, "run") as run:
                    cases = sanity.run_part(journey, spec, mock.Mock(platform=platform), mock.Mock(only=[]), "p", Path("x"), [])
                run.assert_not_called()
                self.assertEqual({(case.outcome, case.reason) for case in cases}, {("notRun", person.NOBODY)})

    def test_every_assisted_case_says_what_to_do(self):
        """Unless the app does it alone, like recovering from iCloud."""
        silent = {id for id, use_case in Spec().use_cases.items() if use_case["risk"] == "assisted" and not use_case.get("person")}
        self.assertEqual(silent, {"backup.icloud.recover", "clientAuth.completeRedirect", "clientAuth.totp.verify"})


if __name__ == "__main__":
    unittest.main()
