# Created by Ahmed Ragab
"""One user in the app on one device: runs flows, and collects what the app saved about them."""

import json
import tempfile
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path

import maestro
from generate_flows import FLOWS, REAL_FUNDS

# What the flows call the settings of a journey.
SETTINGS = {"enclave": "ENCLAVE", "presignatures": "PRESIGNATURES", "preGeneratedWallet": "PRE_GENERATED_WALLET"}
SIGN_UP, SIGN_IN, SKIP_SIGN_IN = "shared/sign-up.yaml", "shared/sign-in.yaml", "shared/skip-sign-in.yaml"
# Without this one the others make no sense.
START = {Path(flow).stem: flow for flow in (SIGN_UP, SIGN_IN, SKIP_SIGN_IN)}


def now():
    """In the format of the app's own files."""
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def on_or_off(value):
    return "on" if value else "off"


def flow_values(device, options, username, password, account="normal"):
    """What the flows read as ${NAME}."""
    return {
        "APP_ID": device.app_id,
        "ENVIRONMENT": options.environment,
        "BACKUP_MODE": options.backup_mode,
        "ACCOUNT_ABSTRACTION": on_or_off(account == "smart"),
        "ENCLAVE": on_or_off(options.enclave),
        "PRESIGNATURES": on_or_off(options.presignatures),
        "PRE_GENERATED_WALLET": on_or_off(options.pre_generated_wallet),
        "USERNAME": username,
        "PASSWORD": password,
        # Replaces default inputs of a use case that runs on its own, like "to=0x1&token=USDC".
        "INPUTS": "",
        # Only the person at the device can give it, see person.py.
        "EMAIL": "",
    }


@dataclass
class Result:
    # The app's records, oldest first.
    records: list
    # The error of each flow that ran, by its name, and None for one that passed.
    errors: dict
    # The last error in the app's log.
    last_error: str = None

    def value_of(self, id):
        """What a use case returned, or None if it didn't pass."""
        record = next((record for record in self.records if record["useCaseID"] == id), None)
        return json.loads(record["json"]) if record and record["outcome"] == "passed" and record.get("json") else None

    @property
    def problem(self):
        """Why something here went wrong, in the app's words if it has any. None if nothing did."""
        for record in self.records:
            if record["outcome"] != "passed":
                return f"{record['useCaseID']}: {record.get('reason') or record['outcome']}"
        failed = next(((name, error) for name, error in self.errors.items() if error), None)
        return failed and f"{failed[0]}: {self.last_error or failed[1]}"


@dataclass
class AppSession:
    device: object
    options: object
    username: str
    password: str
    account: str = "normal"
    # Where the pictures go. None keeps none.
    pictures: Path = None
    # The SDK options of a journey, which win over the ones of the command line.
    settings: dict = None
    started: str = field(default_factory=now)
    # Everything this user ran, oldest first.
    records: list = field(default_factory=list)

    def run(self, flows, **more):
        """Runs flows in order. `more` adds values that they read. A failed sign-in stops them."""
        if any(flow.startswith(REAL_FUNDS) for flow in flows) and self.options.spend_real_funds is not True:
            raise maestro.MaestroError("This would spend real funds. Only the Mainnet suite does that")
        started = now()
        values = flow_values(self.device, self.options, self.username, self.password, self.account)
        values |= {SETTINGS[name]: on_or_off(value) for name, value in (self.settings or {}).items()} | more
        needed = Path(flows[0]).stem if flows[0] in START.values() else None
        with tempfile.TemporaryDirectory() as output:
            errors = maestro.run(self.device, [FLOWS / flow for flow in flows], values, Path(output), needed)
            if self.pictures:
                maestro.keep_pictures(Path(output), self.pictures)
        records = self.device.runs(started)
        self.records += records
        return Result(records, errors, self.device.last_error(started))
