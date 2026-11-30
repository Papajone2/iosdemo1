import importlib.util
from pathlib import Path
import struct
import tempfile
import unittest
import zipfile

SCRIPT = Path(__file__).resolve().parents[1] / "prepare-ios-engine.py"
SPEC = importlib.util.spec_from_file_location("ios_engine", SCRIPT)
engine = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(engine)


def macho(platform=2, minimum=0x00100400, cpu=0x0100000C):
    return struct.pack("<8I", 0xFEEDFACF, cpu, 0, 6, 1, 24, 0, 0) + struct.pack("<6I", 0x32, 24, platform, minimum, 0, 0)


class AppleEnginePackagingTests(unittest.TestCase):
    def test_physical_iphone_and_simulator_are_distinct(self):
        engine.inspect_macho(macho(), 2)
        engine.inspect_macho(macho(platform=7), 7)
        with self.assertRaises(ValueError):
            engine.inspect_macho(macho(platform=7), 2)

    def test_wrong_architecture_and_minimum_os_fail_closed(self):
        for data in (macho(cpu=7), macho(minimum=0x00110000), b"bad"):
            with self.assertRaises(ValueError):
                engine.inspect_macho(data, 2)

    def test_unverified_release_bytes_are_never_extracted(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "engine.zip"
            with zipfile.ZipFile(path, "w") as archive:
                archive.writestr("unsafe", "not the pinned release")
            with self.assertRaisesRegex(ValueError, "checksum mismatch"):
                engine.checked_archive(path)


if __name__ == "__main__":
    unittest.main()
