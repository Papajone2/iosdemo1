#!/usr/bin/env python3
"""Verify the pinned upstream iOS binaries and package an Apple XCFramework."""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import shutil
import struct
import subprocess
import tempfile
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("android_engine", ROOT / "scripts/fetch-monero-engine.py")
ENGINE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(ENGINE)
REVISION = "3bfb3856a838f2bf6b729501837bb0295dedf25d"
HEADER_URL = f"https://raw.githubusercontent.com/MrCyjaneK/monero_c/{REVISION}/monero_libwallet2_api_c/src/main/cpp/monero_wallet2_api_c.h"
HEADER_SHA256 = "f1f24af3a9ae7e136c67fbbeffb1af0f7a3dd6cb70a7c43d5bd36a60fdb4a64f"
DEST = ROOT / "artifacts/monero2014/modules/monero-engine/ios/Frameworks"
ANDROID_ASSETS = ROOT / "artifacts/monero2014/modules/monero-engine/android/src/main/assets"
TARGETS = {"aarch64-apple-ios": ("iphoneos", 2), "aarch64-apple-ios-simulator": ("iphonesimulator", 7)}
NOTICES = {
    "monero_c-LGPL3.txt": (f"https://raw.githubusercontent.com/MrCyjaneK/monero_c/{REVISION}/LICENSE",
                         "e3a994d82e644b03a792a930f574002658412f62407f5fee083f2555c5f23118"),
    "monero-BSD3.txt": ("https://raw.githubusercontent.com/monero-project/monero/dbcc7d212c094bd1a45f7291dbb99a4b4627a96d/LICENSE",
                       "c2fe351163f4e0cee45d38e9481f2ea60f3cb77b24f818c4a2c740383f2f4cb2"),
    "GPL3.txt": ("https://raw.githubusercontent.com/gcc-mirror/gcc/releases/gcc-15.2.0/COPYING3",
                 "8ceb4b9ee5adedde47b31e975c1d90c73ad27b6b165a1dcd80c7c545eb65b903"),
}


def checked_archive(path):
    with path.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    if digest != ENGINE.SHA256:
        raise ValueError("Native engine checksum mismatch; refusing to package.")
    return zipfile.ZipFile(path)


def inspect_macho(data, expected_platform):
    if len(data) < 32:
        raise ValueError("Truncated Mach-O")
    magic, cpu, _, kind, count, command_bytes, _, _ = struct.unpack_from("<8I", data)
    if magic != 0xFEEDFACF or cpu != 0x0100000C or kind != 6:
        raise ValueError("Expected an ARM64 Mach-O dynamic library")
    offset = 32
    found = False
    for _ in range(count):
        command, size = struct.unpack_from("<II", data, offset)
        if size < 8 or offset + size > 32 + command_bytes:
            raise ValueError("Invalid Mach-O load command")
        if command == 0x32:
            platform, minimum, _ = struct.unpack_from("<III", data, offset + 8)
            if platform != expected_platform or minimum > 0x00100400:
                raise ValueError("Engine platform/minimum OS is incompatible with iOS 16.4")
            found = True
        offset += size
    if not found:
        raise ValueError("Missing Apple build-version load command")


def prepare_username_reporting(config_path, resources, android_assets=None):
    """Bundle the reporting config, requiring a PEM key only when reporting is enabled."""
    assets = android_assets or ANDROID_ASSETS
    config = json.loads(config_path.read_text())
    if not isinstance(config, dict) or not isinstance(config.get("enabled"), bool):
        raise SystemExit("Username reporting config must include a boolean enabled flag.")
    shutil.copyfile(config_path, resources / "username-reporting.json")
    if not config["enabled"]:
        return
    key_name = config.get("public_key_file")
    if not isinstance(key_name, str):
        raise SystemExit("Enabled username reporting requires a public_key_file.")
    public_key = assets / key_name
    if public_key.parent != assets or public_key.suffix != ".pem" or not public_key.is_file():
        raise SystemExit("Enabled username reporting requires a PEM key in the native assets directory.")
    subprocess.run(["openssl", "rsa", "-pubin", "-in", str(public_key), "-RSAPublicKey_out",
        "-outform", "DER", "-out", str(resources / "username-public.der")], check=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--verify-only", action="store_true", help="Check archive/platforms without Apple tools")
    args = parser.parse_args()
    archive_path = ENGINE.ARCHIVE
    if not archive_path.exists():
        archive_path.parent.mkdir(parents=True, exist_ok=True)
        temporary = archive_path.with_suffix(".partial")
        urllib.request.urlretrieve(ENGINE.URL, temporary)
        temporary.replace(archive_path)
    with checked_archive(archive_path) as archive:
        binaries = {}
        for target, (_, platform) in TARGETS.items():
            data = archive.read(f"{ENGINE.TAG}/{target}/libmonero_wallet2_api_c.dylib")
            inspect_macho(data, platform)
            binaries[target] = data
            print(f"Verified {target}: {len(data)} bytes")
    if args.verify_only:
        return
    for tool in ("xcodebuild", "install_name_tool", "codesign", "openssl"):
        if not shutil.which(tool):
            raise SystemExit(f"{tool} is required. Run packaging on macOS with Xcode.")
    with urllib.request.urlopen(HEADER_URL, timeout=60) as response:
        header = response.read()
    if hashlib.sha256(header).hexdigest() != HEADER_SHA256:
        raise SystemExit("Native API header checksum mismatch.")
    # The generated checksum header isn't needed by any exported declaration.
    header = header.replace(b'#include "monero_checksum.h"', b"")
    DEST.mkdir(parents=True, exist_ok=True)
    output = DEST / "MoneroWalletC.xcframework"
    if output.exists():
        shutil.rmtree(output)
    with tempfile.TemporaryDirectory() as tmp:
        command = ["xcodebuild", "-create-xcframework"]
        for target, (sdk, _) in TARGETS.items():
            framework = Path(tmp) / sdk / "MoneroWalletC.framework"
            (framework / "Headers").mkdir(parents=True)
            (framework / "Modules").mkdir()
            binary = framework / "MoneroWalletC"
            binary.write_bytes(binaries[target])
            os.chmod(binary, 0o755)
            subprocess.run(["install_name_tool", "-id", "@rpath/MoneroWalletC.framework/MoneroWalletC",
                "-change", "/System/Library/Frameworks/IOKit.framework/Versions/A/IOKit",
                "/System/Library/Frameworks/IOKit.framework/IOKit", str(binary)], check=True)
            # Apple's older install_name_tool rejects the upstream simulator's
            # LINKEDIT layout if codesign removes its signature first.
            subprocess.run(["codesign", "--remove-signature", str(binary)], check=True)
            (framework / "Headers/MoneroWalletC.h").write_bytes(header)
            (framework / "Modules/module.modulemap").write_text(
                'framework module MoneroWalletC { umbrella header "MoneroWalletC.h" export * }\n')
            info = {"CFBundleExecutable": "MoneroWalletC", "CFBundleIdentifier": "com.monero2014.MoneroWalletC",
                "CFBundleName": "MoneroWalletC", "CFBundlePackageType": "FMWK",
                "CFBundleShortVersionString": "1.0", "CFBundleVersion": "1",
                "MinimumOSVersion": "16.4", "CFBundleSupportedPlatforms": ["iPhoneOS" if sdk == "iphoneos" else "iPhoneSimulator"]}
            (framework / "Info.plist").write_bytes(plistlib.dumps(info))
            command += ["-framework", str(framework)]
        subprocess.run(command + ["-output", str(output)], check=True)
    resources = DEST / "Resources"
    resources.mkdir(exist_ok=True)
    for name, (url, digest) in NOTICES.items():
        with urllib.request.urlopen(url, timeout=60) as response:
            data = response.read()
        if hashlib.sha256(data).hexdigest() != digest:
            raise SystemExit(f"License checksum mismatch: {name}")
        (resources / name).write_bytes(data)
    (resources / "SOURCE.txt").write_text(
        f"Monero C wrapper source, submodule revisions, patches and build recipes:\n"
        f"https://github.com/MrCyjaneK/monero_c/tree/{REVISION}\n"
        f"Release: {ENGINE.URL}\n"
        "Apple libraries are dynamically embedded in MoneroWalletC.xcframework.\n")
    prepare_username_reporting(ANDROID_ASSETS / "username-reporting.json", resources)
    print(f"Prepared {output}")


if __name__ == "__main__":
    main()
