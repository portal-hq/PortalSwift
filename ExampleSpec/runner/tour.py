#!/usr/bin/env python3
# Created by Ahmed Ragab
"""Takes a picture of every screen of the app, to look at after a change in the design.

    python3 ExampleSpec/runner/tour.py

    --appearance   light or dark. Both by default, one after the other

Its other options are those of sanity.py.

The pictures go to sanity-runs/<date>-<device>-tour/light and dark. It checks nothing but that each screen
can be reached.
"""

import secrets
import sys
import tempfile
from pathlib import Path

import generate_flows
import builds
import maestro
from app_session import flow_values
from devices import REPO, DeviceError, find_device
from sanity import argument_parser, new_folder, new_user


def main():
    parser = argument_parser(__doc__)
    parser.add_argument("--appearance", choices=["light", "dark"])
    options = parser.parse_args()

    failed = False
    try:
        device = find_device(options)
        folder = new_folder(device, "tour")
        device.prepare(options)
        before = device.appearance()
        for appearance in [options.appearance] if options.appearance else ["light", "dark"]:
            print(appearance)
            device.set_appearance(appearance)
            values = flow_values(device, options, new_user(device), secrets.token_urlsafe(16))
            with tempfile.TemporaryDirectory() as output:
                errors = maestro.run(device, [generate_flows.FLOWS / "tour.yaml"], values, Path(output))
                maestro.keep_pictures(Path(output), folder / appearance)
            if errors["tour"]:
                print(f"  {errors['tour']}")
                failed = True
        device.set_appearance(before)
    except (DeviceError, builds.BuildError, maestro.MaestroError) as error:
        print(error)
        return 2
    print(f"Pictures: {folder.relative_to(REPO)}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
