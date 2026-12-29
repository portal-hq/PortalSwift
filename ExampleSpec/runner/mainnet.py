# Created by Ahmed Ragab
"""The Mainnet suite: trades with real funds, as the one prepared user whose balance is the most it can
spend.

Each use case is a test of its own, so nothing more is sent after one that didn't pass. A journey reads
the balance first, and doesn't start when the wallet has less than MAINNET_FUNDS in data/ asks for."""

import json
import re
import time
from decimal import Decimal
from urllib.parse import urlencode

import report
from app_session import SIGN_IN, AppSession
from generate_flows import path_of
from spec import FOLDER
from test_users import TestUsers, describe, only_one_run

ROLE = "mainnet"
STATE, RECOVER, ASSETS = "wallet.state", "backup.password.recover", "api.getAssets.evm"
# ${lifi.tradeAsset.txHash}: a field of what a use case before it returned.
EARLIER = re.compile(r"\$\{([\w.]+)\}")


class NotReady(Exception):
    """Why nothing can be spent."""


def run(parts, spec, device, options, folder):
    """The cases of the suite, and what the report says about the money."""
    if any(part.role != ROLE for part in parts):
        raise ValueError("Only what the Mainnet user runs belongs in this suite")
    user = TestUsers().find(ROLE, options.platform, options.environment, options.backup_mode)
    if user is None:
        return none_of(parts, f"There is no {ROLE} user. See TEST_USERS.md"), []
    with only_one_run(f"{ROLE}-{options.platform}"):
        trader = Trader(user, spec, device, options, folder)
        try:
            trader.sign_in()
            before = trader.read_balances(trader.networks_of(parts))
        except NotReady as problem:
            return none_of(parts, str(problem)), []
        cases = [case for part in parts for case in trader.run(part)]
        for case in cases:
            case.user = f"{ROLE} user"
        if trader.problem:
            return cases, [("Real funds before", in_words(before)), ("Real funds after", trader.problem)]
        after = trader.balances
        return cases, [("Real funds before", in_words(before)), ("Real funds after", in_words(after)), ("Spent", in_words(spent(before, after)))]


def none_of(parts, reason):
    return [report.Case(use_case["id"], part.title, "notRun", reason) for part in parts for use_case in part.use_cases]


class Trader:
    """The Mainnet user in the app."""

    def __init__(self, user, spec, device, options, folder):
        self.user, self.spec, self.folder = user, spec, folder
        self.session = AppSession(device, options, user["username"], user["password"])
        self.funds = json.loads((FOLDER / "data" / f"{options.environment}.json").read_text())["MAINNET_FUNDS"]
        # By network and token. The last ones that were read.
        self.balances = {}
        # Why nothing more can run.
        self.problem = None

    def sign_in(self):
        """Ends on Home with the documented wallet on this device, or raises."""
        is_here = self.session.device.lasting_id in self.user["devices"]
        flows = [SIGN_IN] + [path_of(self.spec.use_cases[id]) for id in ([] if is_here else [RECOVER]) + [STATE]]
        result = self.session.run(flows)
        if result.problem:
            raise NotReady(f"{describe(self.user).capitalize()} couldn't sign in. {result.problem}")
        if result.value_of(STATE)["addresses"].get("eip155", "").lower() != self.user["addresses"]["eip155"].lower():
            raise NotReady("The wallet that signed in isn't the one in test-users.local.json, so nothing is spent")

    def networks_of(self, parts):
        keys = {part.journey for part in parts} | {use_case["id"] for part in parts for use_case in part.use_cases}
        return sorted({need["network"] for key in keys for need in self.funds.get(key, [])})

    def read_balances(self, networks):
        for network in networks:
            assets = self.session.run([path_of(self.spec.use_cases[ASSETS])], INPUTS=urlencode({"network": network})).value_of(ASSETS)
            if assets is None:
                raise NotReady(f"The balance on {network} can't be read, so nothing is spent")
            held = [assets["nativeBalance"], *(assets.get("tokenBalances") or [])]
            self.balances = {key: amount for key, amount in self.balances.items() if key[0] != network}
            self.balances |= {(network, token["symbol"]): Decimal(token["balance"]) for token in held}
        return dict(self.balances)

    def missing(self, key):
        """What the wallet has too little of for a journey or a use case, or None."""
        for need in self.funds.get(key, []):
            has = self.balances.get((need["network"], need["token"]), Decimal(0))
            if has < Decimal(need["amount"]):
                return f"The Mainnet wallet has {has:f} {need['token']} on {need['network']}, and this needs {need['amount']}"
        return None

    def run(self, part):
        """The cases of a journey, or of the use cases that run on their own."""
        cases, earlier, blocker = [], {}, self.missing(part.journey)
        steps = part.steps or [{}] * len(part.use_cases)
        for number, (use_case, step) in enumerate(zip(part.use_cases, steps), 1):
            id = use_case["id"]
            if reason := self.problem or blocker or self.missing(id):
                cases.append(report.Case(id, part.title, "notRun", reason))
                continue
            self.session.pictures = self.folder / "screenshots" / report.folder_of(part.title) / f"{number:02d}"
            result = self.session.run([path_of(use_case)], INPUTS=inputs_of(step, earlier))
            cases += report.judge_alone([id], part.title, result.records, result.errors)
            if cases[-1].outcome == "passed":
                earlier[id] = result.value_of(id)
                time.sleep(step.get("waitSeconds", 0))
            elif part.journey:
                blocker = f"{id} didn't pass"
            if not part.journey:
                self.read_again(id)
        if part.journey:
            self.read_again(part.journey)
        return cases

    def read_again(self, key):
        """What a journey or a use case left, for the next one."""
        try:
            self.read_balances(sorted({need["network"] for need in self.funds.get(key, [])}))
        except NotReady as problem:
            self.problem = str(problem)


def inputs_of(step, earlier):
    """What the app fills in instead of the default inputs, like `action=repay&args={…}`."""
    inputs = {name: filled(value, earlier) for name, value in step.get("inputs", {}).items()}
    return urlencode({name: value if isinstance(value, str) else json.dumps(value) for name, value in inputs.items()})


def filled(value, earlier):
    """The value with the results of earlier use cases in it."""
    if isinstance(value, dict):
        return {name: filled(child, earlier) for name, child in value.items()}
    if not isinstance(value, str):
        return value
    return EARLIER.sub(lambda match: str(result_of(match[1], earlier)), value)


def result_of(name, earlier):
    """`borrow.getMarket.id` is the field `id` of what `borrow.getMarket` returned."""
    id = next(id for id in earlier if name.startswith(f"{id}."))
    value = earlier[id]
    for key in name.removeprefix(f"{id}.").split("."):
        value = value[int(key)] if isinstance(value, list) else value[key]
    return value


def spent(before, after):
    """What a deposit left at a partner counts as spent too."""
    differences = {key: before.get(key, Decimal(0)) - after.get(key, Decimal(0)) for key in sorted(before.keys() | after.keys())}
    return {key: amount for key, amount in differences.items() if amount}


def in_words(balances):
    return ", ".join(f"{amount:f} {token} on {network}" for (network, token), amount in balances.items()) or "nothing"
