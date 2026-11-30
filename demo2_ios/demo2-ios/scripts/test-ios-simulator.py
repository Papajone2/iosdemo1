#!/usr/bin/env python3
"""Launch the real Release app and capture its first screen on an ARM64 simulator."""
import json
from pathlib import Path
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]


def run(*args):
    return subprocess.check_output(args, text=True)


def main():
    devices = json.loads(run("xcrun", "simctl", "list", "devices", "available", "-j"))
    candidates = [device for runtime, entries in devices["devices"].items() if ".iOS-" in runtime
                  for device in entries if device["name"].startswith("iPhone")]
    if not candidates:
        raise SystemExit("No iPhone simulator runtime is available.")
    device = candidates[0]
    udid = device["udid"]
    if device["state"] != "Booted":
        run("xcrun", "simctl", "boot", udid)
    run("xcrun", "simctl", "bootstatus", udid, "-b")
    app = ROOT / ".cache/ios-simulator/Build/Products/Release-iphonesimulator/MoneroWallet.app"
    run("codesign", "--verify", "--deep", "--strict", str(app))
    run("xcrun", "simctl", "install", udid, str(app))
    run("xcrun", "simctl", "launch", udid, "com.monero2014.wallet")
    time.sleep(15)
    output = ROOT / "generated-artifacts/ios"
    (output / "simulator-udid.txt").write_text(udid)
    run("xcrun", "simctl", "io", udid, "screenshot", str(output / "iphone-launch.png"))
    # A launch that immediately crashed is not a passing smoke check.
    processes = run("xcrun", "simctl", "spawn", udid, "launchctl", "list")
    if "com.monero2014.wallet" not in processes:
        raise SystemExit("The iPhone app exited after launch; inspect simulator crash reports.")
    print("Release app remained running; onboarding screenshot captured. Funded wallet flows not tested.")


if __name__ == "__main__":
    main()
