# Created by Ahmed Ragab
"""Reads the shared catalog, checks its format, and says what a suite runs."""

import json
import re
from dataclasses import dataclass
from pathlib import Path

FOLDER = Path(__file__).resolve().parent.parent
CREATE_WALLET = "wallet.create"
FUND_WALLET = "send.fundWallet"
# The suites whose use cases a suite runs on their own. Full runs all that Quick does, and more.
INCLUDED = {"full": {"quick", "full"}}
# What a use case can ask for although nobody is signed in.
WITHOUT_USER = {"clientAuth", "signedOut"}


@dataclass(frozen=True)
class Part:
    """The part of a suite that one user runs."""

    title: str
    # "none" for one that starts signed out.
    account: str
    use_cases: list
    # The journey it is. In a journey the first use case that doesn't pass ends it.
    journey: str = None
    # The prepared test user that runs it. None when a new user does.
    role: str = None
    # The SDK options it runs with. None for the ones of the command line.
    settings: dict = None
    # What the steps of a journey run with: `inputs`, and `waitSeconds` for money that takes a while to arrive.
    steps: list = None

    @property
    def needs_settings(self):
        """False for a drill, which works in every environment."""
        return any(use_case["requires"] for use_case in self.use_cases)

    @property
    def needs_user(self):
        return self.account != "none" and any(needs_user(use_case) for use_case in self.use_cases)


class Spec:
    def __init__(self, folder=FOLDER):
        self.catalog = json.loads((folder / "catalog.json").read_text())
        self.schema = json.loads((folder / "catalog.schema.json").read_text())
        self.use_cases = {use_case["id"]: use_case for use_case in self.catalog["useCases"]}

    def groups(self):
        """The groups that have use cases, each with them."""
        groups = [group["id"] for section in self.catalog["sections"] for group in section["groups"]]
        members = {group: [u for u in self.use_cases.values() if u["group"] == group] for group in groups}
        return {group: use_cases for group, use_cases in members.items() if use_cases}

    def parts(self, suite, platform, only=()):
        """
        The same split as the app's own `Catalog.parts(of:)`. `only` picks some use cases, journeys or groups.
        A group brings the journeys of the use cases that can't run alone.
        Real funds are spent only by the Mainnet suite, so `only` leaves those use cases out of the others. That
        suite runs nothing else on its own, and a use case that it names brings its journey, which knows the inputs.
        """
        spends = suite == "mainnet"
        needs_journey = {id for id, u in self.use_cases.items() if not u["suites"] and (u["group"] in only or spends and id in only)}
        journeys = [
            Part(j["title"], j["account"], self.use_cases_of(j), j["id"], role=self.role_of_journey(j), settings=j.get("settings"), steps=j.get("steps"))
            for j in self.catalog["journeys"]
            if suite in j["suites"] and platform in j.get("platforms", [platform]) and (not only or j["id"] in only or needs_journey & set(j["useCases"]))
        ]
        suites = INCLUDED.get(suite, {suite})
        every = [u for u in self.use_cases.values() if suites & set(u["suites"]) and u["platforms"][platform] == "available"]
        if only:
            every = [u for u in self.use_cases.values() if u["platforms"][platform] == "available" and {u["id"], u["group"]} & set(only)]
            every = [u for u in every if u["id"] not in needs_journey or u["id"] in only and not spends]
            every = [u for u in every if (u["risk"] == "mainnet") == spends]
            every = [u for u in every if not spends or u["suites"] != ["onDemand"] or u["id"] in only]
        signed_out = [u for u in every if "signedOut" in u["requires"]]
        alone = [u for u in every if not role_of(u) and u not in signed_out]
        smart = [u for u in alone if "aaClient" in u["requires"]]
        normal = [u for u in alone if u not in smart]
        users = [("Normal account", "normal", normal), ("Smart account", "smart", smart)]
        return (
            journeys
            + [Part(title, account, self._with_wallet(cases)) for title, account, cases in users if cases]
            + ([Part("Signed out", "none", signed_out)] if signed_out else [])
            + [
                Part(f"{role.capitalize()} user", "normal", [u for u in every if role_of(u) == role], role=role)
                for role in sorted({role_of(u) for u in every} - {None})
            ]
        )

    def use_cases_of(self, journey):
        return [self.use_cases[id] for id in journey["useCases"]]

    def role_of_journey(self, journey):
        """The prepared test user that runs it, or None. One user runs all of it."""
        return next(filter(None, map(role_of, self.use_cases_of(journey))), None)

    def _with_wallet(self, use_cases):
        """Each user starts without a wallet and without funds, so getting them comes first."""
        if not any(needs_user(use_case) for use_case in use_cases):
            return use_cases
        first = [CREATE_WALLET]
        if any(need.startswith("funds:") for use_case in use_cases for need in use_case["requires"]):
            first.append(FUND_WALLET)
        return [self.use_cases[id] for id in first] + [u for u in use_cases if u["id"] not in first]

    def problems(self):
        """What is wrong with the catalog. Empty when it is fine."""
        found = list(violations(self.catalog, self.schema, self.schema))
        if found:
            return found
        if len(self.use_cases) != len(self.catalog["useCases"]):
            found.append("useCases: an ID is used twice")
        groups = {group["id"] for section in self.catalog["sections"] for group in section["groups"]}
        found += [f"{u['id']}: there is no group {u['group']}" for u in self.use_cases.values() if u["group"] not in groups]
        for journey in self.catalog["journeys"]:
            found += [f"journey {journey['id']}: there is no use case {id}" for id in journey["useCases"] if id not in self.use_cases]
            if len(journey.get("steps", journey["useCases"])) != len(journey["useCases"]):
                found.append(f"journey {journey['id']}: steps and useCases need the same length")
        return found


def needs_user(use_case):
    return bool(set(use_case["requires"]) - WITHOUT_USER)


def fields_of(use_case):
    """The inputs that it has on either platform."""
    inputs = use_case["inputs"]
    return [field for platform in inputs.values() for field in platform] if isinstance(inputs, dict) else inputs


def role_of(use_case):
    """The prepared test user it needs, or None. Real funds are only ever spent by the Mainnet user."""
    if use_case["risk"] == "mainnet":
        return "mainnet"
    return next((need.split(":")[1] for need in use_case["requires"] if need.startswith("role:")), None)


def time_limit(use_case):
    """How long the app lets it run, in seconds. The same rule as `CatalogEntry.timeLimit`."""
    return use_case.get("timeoutSeconds") or (30 if use_case["risk"] == "read" else 60)


TYPES = {"object": dict, "array": list, "string": str, "number": (int, float)}


def violations(value, schema, root, path="catalog"):
    """Checks a value against the parts of JSON Schema that catalog.schema.json uses."""
    if "$ref" in schema:
        schema = root["definitions"][schema["$ref"].split("/")[-1]]
    if "anyOf" in schema:
        if all(any(violations(value, option, root, path)) for option in schema["anyOf"]):
            yield f"{path}: {value!r} has none of the allowed forms"
        return
    if "enum" in schema:
        if value not in schema["enum"]:
            yield f"{path}: {value!r} is not one of {', '.join(schema['enum'])}"
        return
    if not isinstance(value, TYPES[schema["type"]]):
        yield f"{path}: expected {schema['type']}, found {value!r}"
        return
    if "pattern" in schema and not re.search(schema["pattern"], value):
        yield f"{path}: {value!r} has the wrong format"
    if isinstance(value, dict):
        properties = schema.get("properties", {})
        for name in schema.get("required", []):
            if name not in value:
                yield f"{path}: {name} is missing"
        for name, child in value.items():
            if name in properties:
                yield from violations(child, properties[name], root, f"{path}.{name}")
            elif schema.get("additionalProperties") is False:
                yield f"{path}: there is no field named {name}"
    if isinstance(value, list):
        for index, child in enumerate(value):
            name = child.get("id", index) if isinstance(child, dict) else index
            yield from violations(child, schema["items"], root, f"{path}[{name}]")
