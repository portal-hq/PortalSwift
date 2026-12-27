# Created by Ahmed Ragab
"""The device a suite runs on: installs the app and reads what the app saved."""

import json
import shutil
import subprocess
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent.parent


class DeviceError(Exception):
    pass


def output_of(*command):
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode:
        raise DeviceError(f"{' '.join(command[:4])} failed: {result.stderr.strip()[-500:]}")
    return result.stdout


class IOSSimulator:
    platform = "ios"
    app_id = "io.portalhq.ios.SPM-Example"

    def __init__(self, name):
        """`name` is the simulator's name or its UDID."""
        lists = json.loads(output_of("xcrun", "simctl", "list", "devices", "available", "-j"))["devices"].values()
        found = [device for devices in lists for device in devices if name in (device["name"], device["udid"])]
        if len(found) != 1:
            raise DeviceError(f"{len(found)} simulators are called {name}. Create one with: xcrun simctl create {name} 'iPhone 17'")
        self.name, self.id = found[0]["name"], found[0]["udid"]

    def install(self, app=None):
        """Installs a built app, or builds it first. The build is signed, because without
        entitlements the Keychain and passkeys don't work."""
        output_of("xcrun", "simctl", "bootstatus", self.id, "-b")
        output_of("xcrun", "simctl", "install", self.id, str(app or self._build()))

    def _build(self):
        project = REPO / "SPM Example" / "SPM Example.xcodeproj"
        products = REPO / "SPM Example" / "build"
        command = [
            "xcodebuild", "build", "-quiet", "-project", str(project), "-scheme", "Portal Example",
            "-destination", f"id={self.id}", "-derivedDataPath", str(products), "-onlyUsePackageVersionsFromResolvedFile",
        ]
        result = subprocess.run(command, capture_output=True, text=True)
        if result.returncode:
            # Only the errors: a full build log also has the values of Secrets.xcconfig.
            errors = [line for line in (result.stdout + result.stderr).splitlines() if "error:" in line]
            raise DeviceError("The build failed:\n" + "\n".join(errors[:20]))
        return products / "Build" / "Products" / "Debug-iphonesimulator" / "Portal Example.app"

    def appearance(self):
        return output_of("xcrun", "simctl", "ui", self.id, "appearance").strip()

    def set_appearance(self, name):
        """light or dark"""
        output_of("xcrun", "simctl", "ui", self.id, "appearance", name)

    def _saved(self, file):
        container = output_of("xcrun", "simctl", "get_app_container", self.id, self.app_id, "data").strip()
        path = Path(container) / "Library" / "Application Support" / file
        lines = path.read_text().splitlines() if path.exists() else []
        return [json.loads(line) for line in lines if line.strip()]

    def runs(self, since):
        """The records of the runs that started after `since`, oldest first. A run that the app
        didn't survive is among them."""
        records = self._saved("Runs/runs.jsonl") + self._saved("Runs/started.jsonl")
        return [record for record in records if record["startedAt"] >= since]

    def log(self, since):
        """The app's log without its sensitive values. Those are in a file that is never read here."""
        return [line for line in self._saved("Logs/log.jsonl") if line["date"] >= since]

    def last_error(self, since):
        """The last error that the app logged, or `None`."""
        errors = [line["message"] for line in self.log(since) if line["level"] == "error"]
        return errors[-1] if errors else None

    def copy_crash_reports(self, since, folder):
        for file in (Path.home() / "Library/Logs/DiagnosticReports").glob("Portal Example-*.ips"):
            if file.stat().st_mtime >= since:
                shutil.copy(file, folder)
