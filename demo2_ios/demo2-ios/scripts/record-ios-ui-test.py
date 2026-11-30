#!/usr/bin/env python3
"""Record real XCTest UI navigation on the native iPhone simulator, without seeds."""
from pathlib import Path
import signal
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "generated-artifacts/ios"


def main():
    udid = (OUTPUT / "simulator-udid.txt").read_text().strip()
    video = OUTPUT / "iphone-onboarding-test.mp4"
    with (OUTPUT / "video-recording.log").open("w") as recording_log:
        recorder = subprocess.Popen([
            "xcrun", "simctl", "io", udid, "recordVideo", "--codec=h264", "--force", str(video)
        ], stdout=recording_log, stderr=subprocess.STDOUT)
        try:
            time.sleep(2)
            with (OUTPUT / "ui-tests.log").open("w") as log:
                result = subprocess.run([
                    "xcodebuild", "-workspace", str(ROOT / "artifacts/monero2014/ios/MoneroWallet.xcworkspace"),
                    "-scheme", "MoneroWallet", "-configuration", "Release",
                    "-destination", f"platform=iOS Simulator,id={udid}",
                    "-derivedDataPath", str(ROOT / ".cache/ios-simulator"),
                    "-resultBundlePath", str(OUTPUT / "OnboardingTests.xcresult"),
                    "ARCHS=arm64", "ONLY_ACTIVE_ARCH=YES", "CODE_SIGNING_ALLOWED=YES", "CODE_SIGN_IDENTITY=-", "ENABLE_TESTABILITY=YES",
                    "-only-testing:MoneroWalletUITests", "test"
                ], stdout=log, stderr=subprocess.STDOUT, timeout=300)
        finally:
            recorder.send_signal(signal.SIGINT)
            recorder.wait(timeout=30)
    if result.returncode:
        raise SystemExit("Native onboarding UI test failed. Inspect ui-tests.log; the recording is not a passing-test claim.")
    if not video.exists() or video.stat().st_size < 1000:
        raise SystemExit("Simulator recording was not produced.")
    print("Recorded native onboarding, wallet-choice screen and backup warning. No wallet generated or recovery phrase recorded.")


if __name__ == "__main__":
    main()
