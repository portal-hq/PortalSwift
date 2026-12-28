# Created by Ahmed Ragab
"""The device a suite runs on: installs the app and reads what the app saved."""

import json
import os
import shutil
import subprocess
import time
from datetime import datetime
from pathlib import Path

from test_users import TestUsers, describe

# PortalSwift, or portal-android when this is its copy of the spec.
REPO = Path(__file__).resolve().parent.parent.parent


class DeviceError(Exception):
    pass


def output_of(*command):
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode:
        raise DeviceError(f"{' '.join(command[:4])} failed: {result.stderr.strip()[-500:]}")
    return result.stdout


class Device:
    """What the runner needs from a device. `_saved` reads a file of the app, one value on each line."""

    def uninstall(self):
        """Removes the app with everything it saved. There is no way around the check: on this device
        a long-lived test user may have the only wallet it can send from."""
        if kept := TestUsers().with_wallet_on(self):
            raise DeviceError(f"{self.name} has the wallet of {' and '.join(map(describe, kept))}, so nothing here removes the app. Use another device")
        self._uninstall()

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


def lines_of(text):
    """The values of a file with one on each line. The app may be writing the last one right now."""
    values = []
    for line in text.splitlines():
        try:
            values.append(json.loads(line))
        except ValueError:
            pass
    return values


class IOSSimulator(Device):
    platform = "ios"
    system = "iOS"
    app_id = "io.portalhq.ios.SPM-Example"

    def __init__(self, name):
        """`name` is the simulator's name or its UDID."""
        lists = json.loads(output_of("xcrun", "simctl", "list", "devices", "available", "-j"))["devices"].values()
        found = [device for devices in lists for device in devices if name in (device["name"], device["udid"])]
        if len(found) != 1:
            raise DeviceError(f"{len(found)} simulators are called {name}. Create one with: xcrun simctl create {name} 'iPhone 17'")
        self.name, self.id = found[0]["name"], found[0]["udid"]
        self.lasting_id = self.id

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

    def _uninstall(self):
        output_of("xcrun", "simctl", "uninstall", self.id, self.app_id)

    def appearance(self):
        return output_of("xcrun", "simctl", "ui", self.id, "appearance").strip()

    def set_appearance(self, name):
        """light or dark"""
        output_of("xcrun", "simctl", "ui", self.id, "appearance", name)

    def _saved(self, file):
        container = output_of("xcrun", "simctl", "get_app_container", self.id, self.app_id, "data").strip()
        path = Path(container) / "Library" / "Application Support" / file
        return lines_of(path.read_text()) if path.exists() else []

    def copy_crash_reports(self, since, folder):
        for file in (Path.home() / "Library/Logs/DiagnosticReports").glob("Portal Example-*.ips"):
            if file.stat().st_mtime >= since:
                shutil.copy(file, folder)


class AndroidEmulator(Device):
    platform = "android"
    system = "Android"
    app_id = "io.portal.android.app"

    def __init__(self, name):
        """`name` is the name of the virtual device. Only emulators are used: a phone can hold a
        wallet that someone needs, and the app here has the same ID as the older one."""
        self.name = name
        # The ID of an emulator is only its port, so another one can have it tomorrow.
        self.lasting_id = name
        self.id = self._running() or self._start()
        self._check_clock()

    def _running(self):
        for line in output_of(adb(), "devices").splitlines():
            serial = line.split("\t")[0]
            if serial.startswith("emulator-") and output_of(adb(), "-s", serial, "emu", "avd", "name").splitlines()[:1] == [self.name]:
                return serial
        return None

    def _start(self):
        emulator = sdk_tool("emulator/emulator")
        if self.name not in output_of(emulator, "-list-avds").split():
            raise DeviceError(f"No emulator is called {self.name}. Create one with an image of Google APIs, without the Play Store")
        # It stays open after the run, as a simulator does.
        subprocess.Popen([emulator, "-avd", self.name], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        for _ in range(90):
            time.sleep(2)
            serial = self._running()
            if serial and subprocess.run([adb(), "-s", serial, "shell", "getprop sys.boot_completed"], capture_output=True, text=True).stdout.strip() == "1":
                return serial
        raise DeviceError(f"{self.name} didn't start in 3 minutes")

    def _check_clock(self):
        """Runs are found by their time, so the two clocks have to agree."""
        difference = abs(int(self._shell("date +%s")) - time.time())
        if difference > 2:
            raise DeviceError(f"The clock of {self.name} is {int(difference)} s off. Restart it with: emulator -avd {self.name} -no-snapshot-load")

    def _shell(self, command):
        return output_of(adb(), "-s", self.id, "shell", command)

    def install(self, app=None):
        """Installs a built app, or builds it first."""
        output_of(adb(), "-s", self.id, "install", "-r", str(app or self._build()))

    def _build(self):
        result = subprocess.run(
            [str(REPO / "gradlew"), "-q", ":example:assembleDebug"], cwd=REPO, stdin=subprocess.DEVNULL, capture_output=True, text=True
        )
        if result.returncode:
            errors = [line for line in (result.stdout + result.stderr).splitlines() if line.startswith("e: ") or "error:" in line]
            raise DeviceError("The build failed:\n" + "\n".join(errors[:20]))
        return REPO / "example/build/outputs/apk/debug/example-debug.apk"

    def _uninstall(self):
        output_of(adb(), "-s", self.id, "uninstall", self.app_id)

    def appearance(self):
        return "dark" if "yes" in self._shell("cmd uimode night") else "light"

    def set_appearance(self, name):
        """light or dark"""
        self._shell(f"cmd uimode night {'yes' if name == 'dark' else 'no'}")

    def _saved(self, file):
        """Android lets nobody read the files of a release build, so that one needs an emulator that
        gives root access. The images with Google APIs do."""
        find = f"if [ -f files/{file} ]; then cat files/{file}; fi"
        own = subprocess.run([adb(), "-s", self.id, "shell", f"run-as {self.app_id} sh -c '{find}'"], capture_output=True, text=True)
        if own.returncode == 0:
            return lines_of(own.stdout)
        output_of(adb(), "-s", self.id, "root")
        output_of(adb(), "-s", self.id, "wait-for-device")
        return lines_of(self._shell(f"cd /data/data/{self.app_id} && {find}"))

    def copy_crash_reports(self, since, folder):
        start = datetime.fromtimestamp(since).strftime("%m-%d %H:%M:%S.000")
        crashes = output_of(adb(), "-s", self.id, "logcat", "-b", "crash", "-d", "-T", start)
        if self.app_id in crashes:
            (folder / "crash.txt").write_text(crashes)


def sdk_tool(path):
    """A program of the Android SDK."""
    installed = shutil.which(Path(path).name)
    if installed:
        return installed
    home = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or Path.home() / "Library/Android/sdk"
    tool = Path(home) / path
    if not tool.exists():
        raise DeviceError(f"{Path(path).name} isn't installed. It comes with Android Studio")
    return str(tool)


def adb():
    return sdk_tool("platform-tools/adb")


DEVICES = {device.platform: device for device in (IOSSimulator, AndroidEmulator)}

# The app that is in the same repository.
OWN_PLATFORM = "ios" if (REPO / "SPM Example").exists() else "android"


def find_device(options):
    """The device that the options of a script name."""
    return DEVICES[options.platform](options.device or f"clean-{options.platform}")
