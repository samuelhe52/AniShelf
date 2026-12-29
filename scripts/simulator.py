#!/usr/bin/env python3
"""Prints the UDID of the booted iOS simulator the Makefile should use.

  simulator.py [name or UDID]

Without an argument, exactly one simulator must be booted. Several agents can each have
their own, so guessing could install over or test on someone else's.
"""

import json
import subprocess
import sys


def main():
    wanted = sys.argv[1].strip() if len(sys.argv) > 1 else ""
    output = subprocess.run(
        ["xcrun", "simctl", "list", "devices", "booted", "-j"], check=True, capture_output=True, text=True
    ).stdout
    booted = [
        device
        for runtime, devices in json.loads(output)["devices"].items()
        if "iOS" in runtime
        for device in devices
        if device.get("isAvailable") and device.get("state") == "Booted"
    ]
    matches = [device for device in booted if wanted.lower() in ("", device["udid"].lower(), device["name"].lower())]
    if len(matches) == 1:
        print(matches[0]["udid"])
        return

    if not booted:
        problem = "No booted simulator found."
    elif not matches:
        problem = f"No booted simulator matches SIM='{wanted}'."
    elif wanted:
        problem = f"Several booted simulators are named '{wanted}'; pass SIM=<UDID>."
    else:
        problem = "Several simulators are booted; pass SIM=<name or UDID>."
    sys.exit("\n".join([problem, *(f"  {device['name']}  {device['udid']}" for device in booted)]))


if __name__ == "__main__":
    main()
