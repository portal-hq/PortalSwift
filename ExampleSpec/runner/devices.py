# Created by Ahmed Ragab
"""The device a suite runs on: installs the app and reads what the app saved."""

import json
import os
import re
import shutil
import subprocess
import time
from datetime import datetime
from pathlib import Path

import builds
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

    # Without it, sanity_screen.py starts what the app can run by itself.
    runs_maestro = True

    def prepare(self, options):
        """Installs the app that the options name, or builds it first."""
        self.install(options.app or self.build(options))

    def uninstall(self):
        """Removes the app with everything it saved."""
        self.refuse_if_needed()
        self._uninstall()

    def refuse_if_needed(self):
        """There is no way around this: a long-lived test user may have its only wallet on this device."""
        if kept := TestUsers().with_wallet_on(self):
            raise DeviceError(f"{self.name} has the wallet of {' and '.join(map(describe, kept))}, so nothing here removes the app. Use another device")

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
    # The Keychain stays when an app is deleted.
    keeps_keys = True

    def __init__(self, name):
        """`name` is the simulator's name or its UDID."""
        lists = json.loads(output_of("xcrun", "simctl", "list", "devices", "available", "-j"))["devices"].values()
        found = [device for devices in lists for device in devices if name in (device["name"], device["udid"])]
        if len(found) != 1:
            raise DeviceError(f"{len(found)} simulators are called {name}. Create one with: xcrun simctl create {name} 'iPhone 17'")
        self.name, self.id = found[0]["name"], found[0]["udid"]
        self.lasting_id = self.id

    def build(self, options):
        return builds.ios(REPO, self.id, options.build, options.sdk)

    def install(self, app):
        """Installs a built app, over the one that is there."""
        output_of("xcrun", "simctl", "bootstatus", self.id, "-b")
        output_of("xcrun", "simctl", "install", self.id, str(app))

    def close(self):
        output_of("xcrun", "simctl", "terminate", self.id, self.app_id)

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
    main_page = "io.portal.android.example.MainActivity"
    keeps_keys = False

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

    def build(self, options):
        return builds.android(REPO, options.build, options.sdk)

    def install(self, app):
        """Installs a built app, over the one that is there. As on iOS, that one may be a newer build."""
        output_of(adb(), "-s", self.id, "install", "-r", "-d", str(app))

    def close(self):
        self._shell(f"am force-stop {self.app_id}")

    @property
    def runs_maestro(self):
        """The helper app that Maestro installs needs Android 7."""
        return int(self._shell("getprop ro.build.version.sdk")) >= 24

    def open(self, launch_options):
        """Starts the app again, because one that is open already doesn't read them."""
        self.close()
        extras = " ".join(f"--es {name} {value}" for name, value in launch_options.items())
        answer = self._shell(f"am start -W -n {self.app_id}/{self.main_page} {extras}")
        if "Status: ok" not in answer:
            raise DeviceError(f"The app didn't open: {answer.strip()[-300:]}")

    def is_open(self):
        return self.app_id in self._shell("ps")

    def on_screen(self):
        """The middle of each element by its ID, without Maestro. Empty while the page moves, so ask again."""
        file = "/data/local/tmp/screen.xml"
        # A screen that is asleep shows nothing, and a dump that fails would leave the one before it.
        page = self._shell(f"input keyevent KEYCODE_WAKEUP; rm -f {file}; uiautomator dump {file} >/dev/null 2>&1; if [ -f {file} ]; then cat {file}; fi")
        found = re.findall(r'resource-id="([^"]+)"[^>]*? bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', page)
        return {id: ((int(left) + int(right)) // 2, (int(top) + int(bottom)) // 2) for id, left, top, right, bottom in found}

    def tap(self, point):
        self._shell(f"input tap {point[0]} {point[1]}")

    def swipe(self, start, end):
        """Slowly, so the page stops where the finger does."""
        self._shell(f"input swipe {start[0]} {start[1]} {end[0]} {end[1]} 800")

    def back_up_data(self):
        """Android's own backup, as it goes to Google Drive on a phone. Here it stays on the device."""
        self._shell("bmgr enable true")
        self._shell(f"bmgr transport {LOCAL_BACKUP}")
        # The app says nothing about encryption, and Android 9 and newer ask where the backup goes.
        self._shell("settings put secure backup_local_transport_parameters is_encrypted=true")
        answer = self._shell(f"bmgr backupnow {self.app_id}")
        if f"Package {self.app_id} with result: Success" not in answer:
            raise DeviceError(f"Android didn't back up the app: {answer.strip()[-300:]}")

    def restore_data(self):
        """True if the app has the runs that it saved before the backup."""
        self._shell(f"bmgr restore 1 {self.app_id}")
        return bool(self.runs(""))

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
        # It has to say so in words: before Android 7, a command that failed ends with 0 too.
        if "yes" in self._shell(f"run-as {self.app_id} true && echo yes || echo no").split():
            return lines_of(self._shell(f"run-as {self.app_id} sh -c '{find}'"))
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


LOCAL_BACKUP = "com.android.localtransport/.LocalTransport"
DEVICES = {device.platform: device for device in (IOSSimulator, AndroidEmulator)}

# The app that is in the same repository.
OWN_PLATFORM = "ios" if (REPO / "SPM Example").exists() else "android"


def find_device(options):
    """The device that the options of a script name."""
    return DEVICES[options.platform](options.device or f"clean-{options.platform}")
