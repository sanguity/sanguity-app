"""scripts/check_iphone.py, on a small app made here: a whole one passes, and each thing it looks for is told."""
import contextlib, io, os, plistlib, struct, sys, tempfile, unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "scripts"))

import check_iphone   # noqa: E402

ARM64, X86_64 = 0x0100000C, 0x01000007
FILES, DISK, BOOT = (check_iphone.APPLE + kind for kind in ("FileTimestamp", "DiskSpace", "SystemBootTime"))
OURS = {FILES: ["C617.1"], DISK: ["E174.1"], BOOT: ["35F9.1"]}
WHOLE = {"CFBundleIdentifier": "com.sanguity.app", "CFBundleExecutable": "Runner", "MinimumOSVersion": "15.0",
         "UIDeviceFamily": [1]}
ASKS = {"NSCameraUsageDescription": "To scan", "NSFaceIDUsageDescription": "To unlock"}
PYTHONS = ("_fstat", "_statfs", "_mach_absolute_time")


def binary(uses=(), says=(), cpu=ARM64, platform=2, ios=(15, 0), old=False):
    """The smallest program with what the check reads: what it's built for, what it uses from outside and what it says to
    objects."""
    names, table = b"\0", b""
    for name in uses:
        table += struct.pack("<IBBHQ", len(names), 0x01, 0, 0, 0)   # from outside
        names += name.encode() + b"\0"
    table += struct.pack("<IBBHQ", len(names), 0x0F, 1, 0, 0)   # its own, so no use
    names += b"_lstat\0"
    said = b"".join(word.encode() + b"\0" for word in says)
    version = ios[0] << 16 | ios[1] << 8
    built = struct.pack("<4I", 0x25, 16, version, 0) if old else struct.pack("<6I", 0x32, 24, platform, version, 0, 0)
    size = 24 + 152 + len(built)
    at = 32 + size
    symbols = struct.pack("<6I", 2, 24, at, len(uses) + 1, at + len(table), len(names))
    words = at + len(table) + len(names)
    segment = struct.pack("<2I16s4Q4I", 0x19, 152, b"__TEXT", 0, 0, 0, 0, 0, 0, 1, 0)
    segment += struct.pack("<16s16s2Q8I", b"__objc_methname", b"__TEXT", 0, len(said), words, 0, 0, 0, 0, 0, 0, 0)
    return struct.pack("<8I", 0xFEEDFACF, cpu, 0, 6, 3, size, 0, 0) + symbols + segment + built + table + names + said


def fat(*parts):
    head, body, at = struct.pack(">2I", 0xCAFEBABE, len(parts)), b"", 8 + 20 * len(parts)
    for part in parts:
        head += struct.pack(">5I", ARM64, 0, at + len(body), len(part), 0)
        body += part
    return head + body


def privacy(uses, **other):
    return {"NSPrivacyTracking": False, "NSPrivacyTrackingDomains": [], "NSPrivacyCollectedDataTypes": [],
            "NSPrivacyAccessedAPITypes": [{"NSPrivacyAccessedAPIType": kind, "NSPrivacyAccessedAPITypeReasons": why}
                                          for kind, why in uses.items()], **other}


class App(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.app = os.path.join(folder.name, "Runner.app")
        self.write("Runner", binary(["_lstat"]))
        self.plist("Info.plist", **WHOLE, ITSAppUsesNonExemptEncryption=False, **ASKS)
        self.plist("PrivacyInfo.xcprivacy", **privacy(OURS))
        self.framework("Python", binary(PYTHONS), OURS)
        self.framework("_json", binary(ios=(13, 0), old=True))
        self.write("parts.bundle/stdlib/json/__init__.pyc", b"code")
        self.write("parts.bundle/stdlib/lib-dynload/_json.fwork", b"Frameworks/_json.framework/_json\n")

    def write(self, name, what):
        path = os.path.join(self.app, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(what)

    def plist(self, name, **what):
        self.write(name, plistlib.dumps(what))

    def framework(self, name, what, uses=None, **other):
        self.write(f"Frameworks/{name}.framework/{name}", what)
        self.plist(f"Frameworks/{name}.framework/Info.plist", **{
            "CFBundleIdentifier": "org.example." + name.replace("_", "-"), "CFBundleExecutable": name,
            "CFBundlePackageType": "FMWK", "CFBundleShortVersionString": "1.0", "CFBundleVersion": "1",
            "CFBundleSupportedPlatforms": ["iPhoneOS"], "MinimumOSVersion": "15.0", **other})
        if uses is not None:
            self.plist(f"Frameworks/{name}.framework/PrivacyInfo.xcprivacy", **privacy(uses))

    def wrong(self):
        with contextlib.redirect_stdout(io.StringIO()):
            return check_iphone.look(self.app)

    def tells(self, *words):
        """There's one thing wrong, and its line has these words."""
        wrong = self.wrong()
        self.assertEqual(len(wrong), 1, wrong)
        for word in words:
            self.assertIn(word, wrong[0])

    def test_a_whole_app_passes(self):
        self.assertEqual(self.wrong(), [])

    def test_what_the_app_may_ask_for(self):
        whole = {**WHOLE, "ITSAppUsesNonExemptEncryption": False}
        self.plist("Info.plist", **whole, **ASKS, NSMicrophoneUsageDescription="Why?")
        self.tells("NSMicrophoneUsageDescription")
        self.plist("Info.plist", **whole, NSFaceIDUsageDescription="To unlock")
        self.tells("NSCameraUsageDescription")

    def test_sound_it_could_record(self):
        for name in ("_AVMediaTypeAudio", "_OBJC_CLASS_$_AVAudioSession", "_OBJC_CLASS_$_AVAudioRecorder", "_AVAudioSessionCategoryRecord"):
            self.write("Runner", binary(["_lstat", name, "_AVMediaTypeVideo", "_OBJC_CLASS_$_AVCaptureDevice"]))
            self.tells("Runner", name, "sound")
        self.write("Runner", binary(["_lstat", "_AVMediaTypeVideo", "_OBJC_CLASS_$_AVCaptureDevice"]))
        self.assertEqual(self.wrong(), [])
        self.framework("Flutter", binary(["_OBJC_CLASS_$_AVAudioSession"]))   # Flutter's own: not ours to change
        self.assertEqual(self.wrong(), [])

    def test_the_camera_package_for_the_iphone(self):
        self.framework("camera_avfoundation", binary())
        self.tells("camera_avfoundation.framework")

    def test_the_files_of_the_camera_package_for_the_iphone(self):   # its program is in the app's own then
        self.write("camera_avfoundation_camera_avfoundation.bundle/Info.plist", b"words")
        self.tells("camera_avfoundation")

    def test_a_use_without_a_reason(self):
        self.framework("extra", binary(["_fstat"]))
        self.tells("extra.framework", "FileTimestamp", "_fstat")

    def test_a_reason_taken_out(self):
        self.framework("Python", binary(PYTHONS), {FILES: ["C617.1"], BOOT: ["35F9.1"]})
        self.tells("Python.framework", "DiskSpace", "_statfs")

    def test_the_app_answers_for_what_its_python_uses(self):
        self.plist("PrivacyInfo.xcprivacy", **privacy({FILES: ["C617.1"], BOOT: ["35F9.1"]}))
        self.tells("Runner.app", "DiskSpace")

    def test_a_use_by_its_name_among_objects_messages(self):
        self.framework("extra", binary(says=["init", "systemUptime"]))
        self.tells("extra.framework", "SystemBootTime", "systemUptime")

    def test_uses_in_swift_and_in_settings(self):
        for name, kind in (("_OBJC_CLASS_$_NSUserDefaults", "UserDefaults"), ("_NSURLVolumeAvailableCapacityKey", "DiskSpace"),
                           ("_$s10Foundation17URLResourceValuesV12creationDateAA0E0VSgvg", "FileTimestamp")):
            self.framework("extra", binary([name]))
            self.tells("extra.framework", kind)

    def test_a_reason_nothing_needs(self):
        self.plist("PrivacyInfo.xcprivacy", **privacy({**OURS, check_iphone.APPLE + "UserDefaults": ["CA92.1"]}))
        self.tells("Runner.app", "UserDefaults", "nothing")

    def test_a_reason_a_framework_no_longer_needs(self):
        more = {**OURS, check_iphone.APPLE + "UserDefaults": ["CA92.1"]}
        self.framework("Python", binary(PYTHONS), more)   # that file is ours
        self.tells("Python.framework", "UserDefaults", "nothing")
        self.framework("Python", binary(PYTHONS), OURS)
        self.framework("Flutter", binary(), more)   # that one came with it
        self.assertEqual(self.wrong(), [])

    def test_the_reasons_of_a_framework_that_uses_nothing_any_more(self):
        self.framework("pydantic_core._pydantic_core", binary(), {FILES: ["C617.1"]})
        self.tells("pydantic_core._pydantic_core.framework", "FileTimestamp", "nothing")

    def test_a_reason_apple_does_not_have(self):
        self.plist("PrivacyInfo.xcprivacy", **privacy({**OURS, DISK: ["C617.1"]}))
        self.tells("PrivacyInfo.xcprivacy", "C617.1")

    def test_what_is_collected_or_followed(self):
        for other in ({"NSPrivacyTracking": True}, {"NSPrivacyTrackingDomains": ["example.org"]}, {"Another": 1},
                      {"NSPrivacyCollectedDataTypes": [{"NSPrivacyCollectedDataType": "NSPrivacyCollectedDataTypeHealth"}]}):
            self.plist("part.bundle/PrivacyInfo.xcprivacy", **privacy({}, **other))
            self.tells("part.bundle", next(iter(other)))

    def test_programs_outside_frameworks(self):
        for name in ("parts.bundle/_ssl.so", "Frameworks/libx.dylib", "parts.bundle/bin/tool", "Frameworks/_json.framework/more"):
            self.write(name, binary())
            self.tells(name)
            os.remove(os.path.join(self.app, name))
        self.write("parts.bundle/libx.a", b"!<arch>\n")
        self.tells("libx.a")

    def test_a_module_whose_framework_is_not_there(self):
        self.write("parts.bundle/x.fwork", b"Frameworks/x.framework/x")
        self.tells("x.fwork")

    def test_parts_for_another_kind_of_phone(self):
        self.framework("extra", binary(cpu=X86_64, platform=7))
        self.tells("extra", "x86_64")
        self.framework("extra", binary(platform=7))
        self.tells("extra", "simulator")
        self.framework("extra", fat(binary(), binary(platform=7)))
        self.tells("extra", "simulator")

    def test_the_oldest_ios(self):
        self.framework("extra", binary(ios=(16, 4)))
        self.tells("extra", "16.4")
        self.framework("extra", binary(), MinimumOSVersion="13.0")
        self.tells("extra", "13.0")

    def test_a_frameworks_own_words(self):
        for key, bad in (("CFBundleIdentifier", "org.example._x"), ("CFBundleIdentifier", "org.example.Python"),
                         ("CFBundlePackageType", "BNDL"), ("CFBundleExecutable", "other"), ("CFBundleVersion", "one"),
                         ("CFBundleShortVersionString", ""), ("CFBundleSupportedPlatforms", ["iPhoneSimulator"])):
            self.framework("extra", binary(), **{key: bad})
            self.tells("extra", key)
        self.framework("extra", binary())
        os.remove(os.path.join(self.app, "Frameworks/extra.framework/Info.plist"))
        self.tells("extra", "Info.plist")

    def test_files_of_tests_and_samples(self):
        for name in ("parts.bundle/tests/x.pyc", "parts.bundle/app/test_x.pyc", "parts.bundle/samples/a.json",
                     "parts.bundle/sample-records.zip"):
            self.write(name, b"x")
            self.tells(name)
            os.remove(os.path.join(self.app, name))

    def test_the_tests_own_part_of_flutter(self):
        self.write("Runner", binary(["_lstat", "_OBJC_CLASS_$_XCTestCase"]))
        self.tells("Runner", "XCTest")

    def test_the_answer_on_encryption(self):
        self.plist("Info.plist", **WHOLE, **ASKS)
        self.tells("ITSAppUsesNonExemptEncryption")

    def test_it_is_for_the_iphone_only(self):
        whole = {**WHOLE, "ITSAppUsesNonExemptEncryption": False, **ASKS}
        for families in ([1, 2], [2], []):
            self.plist("Info.plist", **{**whole, "UIDeviceFamily": families})
            self.tells("UIDeviceFamily", str(families))
        self.plist("Info.plist", **{key: it for key, it in whole.items() if key != "UIDeviceFamily"})
        self.tells("UIDeviceFamily", "None")
        self.plist("Info.plist", **whole, **{"UISupportedInterfaceOrientations~ipad": ["UIInterfaceOrientationPortrait"]})
        self.tells("UISupportedInterfaceOrientations~ipad")

    def test_the_icons_xcode_names_for_an_ipad(self):
        whole = {**WHOLE, "ITSAppUsesNonExemptEncryption": False, **ASKS, "CFBundleIcons~ipad": {"CFBundlePrimaryIcon": {"CFBundleIconName": "AppIcon"}}}
        self.plist("Info.plist", **whole)
        self.assertEqual(self.wrong(), [])
        for key in ("CFBundleIconFiles~ipad", "UILaunchScreen~ipad"):
            self.plist("Info.plist", **whole, **{key: []})
            self.tells(key)
            self.assertNotIn("CFBundleIcons~ipad", "".join(self.wrong()))

    def test_something_it_cannot_read_is_told(self):
        self.write("Frameworks/_json.framework/_json", binary()[:90])
        self.tells("_json", "read")


if __name__ == "__main__":
    unittest.main()
