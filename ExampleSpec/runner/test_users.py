# Created by Ahmed Ragab
"""The long-lived test users and the devices that hold their wallets.

They are in test-users.local.json, which git ignores. TEST_USERS.md says what each role is for, and
test-users.example.json shows the format."""

import fcntl
import json
import tempfile
from contextlib import contextmanager
from pathlib import Path

from spec import FOLDER

FILE = FOLDER / "test-users.local.json"


class TestUsers:
    def __init__(self, file=FILE):
        self.file = file
        self._read()

    def _read(self):
        content = json.loads(self.file.read_text()) if self.file.exists() else {}
        self.users, self.devices = content.get("users", []), content.get("devices", [])

    def find(self, role, platform, environment, backup_mode):
        """The user of a role for one app, or None. Each platform and backup mode has its own."""
        wanted = {"role": role, "platform": platform, "environment": environment, "backupMode": backup_mode}
        return next((user for user in self.users if wanted.items() <= user.items()), None)

    def with_wallet_on(self, device):
        """The users whose wallet would be lost if this device were cleared."""
        return [user for user in self.users if device.lasting_id in user["devices"]]

    def save(self, user, device):
        """Adds or replaces one user and one device. The file is read again first, because the setup of
        another platform may have written it in the meantime."""
        with only_one_run("users"):
            self._read()
            self.users = [other for other in self.users if other["username"] != user["username"]] + [user]
            self.devices = [other for other in self.devices if other["id"] != device["id"]] + [device]
            # Only the owner can read it, because it has passwords.
            draft = self.file.with_suffix(".tmp")
            draft.touch(mode=0o600)
            draft.write_text(json.dumps({"users": self.users, "devices": self.devices}, indent=2, ensure_ascii=False) + "\n")
            # The Android repo's copy is a link to this file, and it has to stay one.
            draft.replace(self.file.resolve())


def describe(user):
    """Never the name: reports and terminals are shared."""
    return f"the {user['role']} user ({user['platform']}, {user['environment']}, {user['backupMode']}-managed backups)"


@contextmanager
def only_one_run(name):
    """Two runs can't use the same thing at once, like the treasury. The second one waits here."""
    with open(Path(tempfile.gettempdir()) / f"portal-example-{name}.lock", "w") as file:
        fcntl.flock(file, fcntl.LOCK_EX)
        yield
