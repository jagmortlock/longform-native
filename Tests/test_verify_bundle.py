"""Synthetic fixtures test the verifier logic, not real compiled app binaries."""
import plistlib
import shutil
import struct
import tempfile
import unittest
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "ci"))
from verify_bundle import verify, parse_binary, IOS, WATCHOS, ARM64, ARM64_32

def binary(platform, cpu):
    # Minimal synthetic Mach-O header and LC_BUILD_VERSION. No executable code.
    command = struct.pack("<6I", 0x32, 24, platform, (17 if platform == IOS else 10) << 16, 26 << 16, 0)
    return struct.pack("<8I",0xFEEDFACF,cpu,0,2,1,len(command),0,0) + command

def make_app(path, plan, supported, identifier, exe, platform, cpu, watch=False):
    path.mkdir(parents=True, exist_ok=True)
    info = dict(CFBundleIdentifier=identifier, CFBundlePackageType="APPL",
                CFBundleSupportedPlatforms=[supported], CFBundleExecutable=exe,
                CFBundleShortVersionString="0.1.0", CFBundleVersion="1")
    if watch:
        info.update(WKApplication=True, WKCompanionAppBundleIdentifier="com.jagmorty.longform")
    (path / "Info.plist").write_bytes(plistlib.dumps(info))
    (path / exe).write_bytes(binary(platform, cpu))
    (path / exe).chmod(0o755)
    shutil.copyfile(plan,path / "programme.json")

class BundleTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.plan = self.root / "programme.json"
        self.plan.write_text('{"days":[]}')
        self.phone = self.root / "Longform.app"
        self.watch = self.phone / "Watch" / "Longform Watch.app"
        make_app(self.phone,self.plan,"iPhoneOS","com.jagmorty.longform","Longform",IOS,ARM64)
        make_app(self.watch,self.plan,"WatchOS","com.jagmorty.longform.watchkitapp","Longform Watch",WATCHOS,ARM64_32,True)
    def tearDown(self):
        self.tmp.cleanup()
    def modify_watch_plist(self, **data):
        p = self.watch / "Info.plist"
        info = plistlib.loads(p.read_bytes()); info.update(data); p.write_bytes(plistlib.dumps(info))
    def test_valid_companion(self):
        result = verify(self.phone,self.plan)
        self.assertEqual(result['watch']['mach_o'][0]['platform'],'watchOS')
        self.assertEqual(result['watch']['mach_o'][0]['architecture'],'arm64_32')
    def test_missing_watch(self):
        shutil.rmtree(self.watch)
        with self.assertRaisesRegex(ValueError,"Expected exactly one"):
            verify(self.phone,self.plan)
    def test_wrong_companion(self):
        self.modify_watch_plist(WKCompanionAppBundleIdentifier="wrong.app")
        with self.assertRaisesRegex(ValueError,"identifier doesn't match"):
            verify(self.phone,self.plan)
    def test_simulator_binary_rejected_even_if_plist_correct(self):
        (self.watch/"Longform Watch").write_bytes(binary(9,ARM64))
        with self.assertRaisesRegex(ValueError,"Wrong Mach-O platform"):
            verify(self.phone,self.plan)
    def test_phone_executable_not_watch_executable(self):
        (self.watch/"Longform Watch").write_bytes(binary(IOS,ARM64))
        with self.assertRaisesRegex(ValueError,"Wrong Mach-O platform"):
            verify(self.phone,self.plan)
    def test_incorrect_version(self):
        self.modify_watch_plist(CFBundleVersion="2")
        with self.assertRaisesRegex(ValueError,"versions do not match"):
            verify(self.phone,self.plan)
    def test_missing_programme(self):
        (self.watch/"programme.json").unlink()
        with self.assertRaisesRegex(ValueError,"Missing training programme"):
            verify(self.phone,self.plan)
    def test_wrong_platform_plist(self):
        self.modify_watch_plist(CFBundleSupportedPlatforms=["WatchSimulator"])
        with self.assertRaisesRegex(ValueError,"Unexpected platform plist"):
            verify(self.phone,self.plan)
    def test_fat_binary_multiple_valid_slices(self):
        a,b=binary(WATCHOS,ARM64),binary(WATCHOS,ARM64_32)
        start=48
        fat=struct.pack(">II",0xcafebabe,2)
        fat+=struct.pack(">5I",ARM64,0,start,len(a),0)
        fat+=struct.pack(">5I",ARM64_32,0,start+len(a),len(b),0)
        (self.watch/"Longform Watch").write_bytes(fat+a+b)
        self.assertEqual(len(verify(self.phone,self.plan)['watch']['mach_o']),2)
    def test_missing_watch_executable(self):
        (self.watch/"Longform Watch").unlink()
        with self.assertRaisesRegex(ValueError,"Missing executable"):
            verify(self.phone,self.plan)
if __name__ == "__main__":
    unittest.main()
