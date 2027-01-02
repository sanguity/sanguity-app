"""What stops a release (scripts/release_check.py), the signing (scripts/sign_release.sh) with keys made for the test, and that
the workflow shows the key to nothing else. Without GitHub: its answers are made up here, and the repositories are small ones."""
import base64, contextlib, glob, io, json, os, re, shutil, subprocess, sys, tempfile, unittest, zipfile
from unittest import mock

import yaml

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))

import release_check   # noqa: E402

FINGERPRINT = ":".join(["AB"] * 32)
PASSWORD = "a password for the test"


def git(where, *words):
    who = ["-c", "user.name=Ben", "-c", "user.email=ben@example.com", "-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false"]
    return subprocess.run(["git", "-C", where, *who, *words], check=True, capture_output=True, text=True).stdout.strip()


def text(*path):
    with open(os.path.join(ROOT, *path), encoding="utf-8") as f:
        return f.read()


class Before(unittest.TestCase):
    """A repository that may be released, and each thing that then stops it."""
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.app, self.engine = (os.path.join(temporary.name, name) for name in ("app", "engine"))
        for where in (self.app, self.engine):
            os.mkdir(where)
            git(where, "init", "-q", "-b", "main")
        git(self.engine, "commit", "-q", "--allow-empty", "-m", "One")
        git(self.engine, "tag", "-a", "v0.4.0", "-m", "0.4.0")
        self.released = git(self.engine, "rev-parse", "HEAD")
        git(self.engine, "commit", "-q", "--allow-empty", "-m", "Two")
        git(self.engine, "tag", "v0.5.0-rc.1")
        self.unreleased = git(self.engine, "rev-parse", "HEAD")

        self.write("pubspec.yaml", "name: sanguity_app\nversion: 0.1.0+4\n")
        self.write("engine.txt", self.released + "\n")
        self.write("assets/privacy-policy.md", "Everything stays on the phone.\n")
        self.write("android/release-key.txt", FINGERPRINT + "\n")
        self.commit()
        git(self.app, "tag", "v0.1.0")
        self.write("pubspec.yaml", "name: sanguity_app\nversion: 0.2.0+5\n")
        self.commit()
        self.checked = {"event": "push", "head_branch": "main", "status": "completed", "conclusion": "success", "run_number": 7}
        self.answers = {
            "environments/release": {"protection_rules": [{"type": "required_reviewers", "reviewers": [{"type": "User"}]}]},
            "releases": [{"tag_name": "v0.4.0", "draft": False, "prerelease": False},
                         {"tag_name": "v0.5.0-rc.1", "draft": False, "prerelease": True}],
        }

    def write(self, name, said):
        path = os.path.join(self.app, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(said)

    def commit(self):
        """On main, here and as GitHub has it."""
        git(self.app, "add", "-A")
        git(self.app, "commit", "-q", "-m", "A change")
        git(self.app, "update-ref", "refs/remotes/origin/main", "HEAD")

    def ask(self, path):
        if "/runs?" in path:
            self.assertIn(git(self.app, "rev-parse", "HEAD"), path)
            return {"workflow_runs": [self.checked] if self.checked else []}
        for end, answer in self.answers.items():
            if path.split("?")[0].endswith(end):
                return answer
        return None

    def wrong(self, tag="v0.2.0", key_outside="false"):
        return release_check.before(self.app, tag, self.ask, "sanguity/sanguity-app", key_outside, self.engine)

    def stops(self, *words, tag="v0.2.0"):
        wrong = self.wrong(tag)
        self.assertEqual(len(wrong), 1, wrong)
        for word in words:
            self.assertIn(word, wrong[0])

    def test_one_that_may_go(self):
        self.assertEqual(self.wrong(), [])

    def test_the_tag_names_another_version(self):
        self.stops("v0.3.0", "0.2.0", "pubspec.yaml", tag="v0.3.0")

    def test_a_tag_that_isnt_a_version(self):
        for tag in ("v1", "v0.2.0-rc.1", "v0.2.0-test.1", "v0.2.0\n", "v$(id)"):
            self.assertIn("v1.2.3", self.wrong(tag)[0], tag)

    def test_a_version_code_that_doesnt_rise(self):
        for code in (4, 3):
            self.write("pubspec.yaml", f"version: 0.2.0+{code}\n")
            self.commit()
            self.stops("v0.1.0", f"+{code}", "+5")

    def test_the_code_of_a_tests_tag_counts_too(self):
        git(self.app, "tag", "v0.2.0-test")
        self.stops("v0.2.0-test", "+6")

    def test_its_own_tag_doesnt_count(self):
        git(self.app, "tag", "v0.2.0")
        self.assertEqual(self.wrong(), [])

    def test_no_version_or_no_code(self):
        self.write("pubspec.yaml", "version: 0.2.0\n")
        self.commit()
        self.stops("pubspec.yaml", "version: 1.2.3+4")

    def test_an_engine_that_isnt_released(self):
        self.write("engine.txt", self.unreleased + "\n")
        self.commit()
        self.stops("engine.txt", "-test")

    def test_no_policy(self):
        os.remove(os.path.join(self.app, "assets/privacy-policy.md"))
        self.commit()
        self.stops("assets/privacy-policy.md", "-test")
        self.write("assets/privacy-policy.md", " \n")
        self.commit()
        self.stops("assets/privacy-policy.md")

    def test_a_test_version_may_lack_the_policy_and_a_released_engine(self):
        os.remove(os.path.join(self.app, "assets/privacy-policy.md"))
        self.write("engine.txt", self.unreleased + "\n")
        self.write("pubspec.yaml", "version: 0.2.0-test+5\n")
        self.commit()
        self.assertEqual(self.wrong("v0.2.0-test"), [])
        wrong = self.wrong("v0.2.0")   # and can't go by the name of one that isn't a test
        self.assertEqual(len(wrong), 3, wrong)
        self.assertIn("0.2.0-test", wrong[0])

    def test_no_key_yet(self):
        for said in ("none yet\n", "", "AB:CD\n"):
            self.write("android/release-key.txt", said)
            self.commit()
            self.stops("android/release-key.txt", "docs/releasing.md")

    def test_a_test_version_needs_the_key_too(self):
        self.write("android/release-key.txt", "none yet\n")
        self.write("pubspec.yaml", "version: 0.2.0-test+5\n")
        self.commit()
        self.stops("android/release-key.txt", tag="v0.2.0-test")

    def test_a_commit_that_isnt_on_main(self):
        git(self.app, "commit", "-q", "--allow-empty", "-m", "Beside main")
        self.stops("main")

    def test_an_older_commit_of_main(self):
        git(self.app, "commit", "-q", "--allow-empty", "-m", "Later")
        git(self.app, "update-ref", "refs/remotes/origin/main", "HEAD")
        git(self.app, "checkout", "-q", "--detach", "HEAD^")
        self.assertEqual(self.wrong(), [])

    def test_checks_that_arent_green(self):
        for change, word in (({"conclusion": "failure"}, "failure"), ({"conclusion": "cancelled"}, "cancelled"),
                             ({"status": "in_progress", "conclusion": None}, "Wait")):
            before, self.checked = self.checked, self.checked | change
            self.stops("check", word)
            self.checked = before

    def test_no_checks_of_this_commit_on_main(self):
        for run in (None, self.checked | {"event": "workflow_dispatch"}, self.checked | {"head_branch": "other"}):
            self.checked = run
            self.stops("check")

    def test_an_environment_that_doesnt_ask(self):
        for answer in (None, {"protection_rules": []}, {"protection_rules": [{"type": "branch_policy"}]},
                       {"protection_rules": [{"type": "required_reviewers", "reviewers": []}]}):
            self.answers["environments/release"] = answer
            self.stops("release", "Required reviewers")

    def test_a_key_that_every_workflow_gets(self):
        for outside in ("true", "", None):   # not said counts as wrong too
            wrong = self.wrong(key_outside=outside)
            self.assertEqual(len(wrong), 1)
            self.assertIn("RELEASE_KEY", wrong[0])

    def test_all_that_is_wrong_is_said_at_once(self):
        self.write("android/release-key.txt", "none yet\n")
        os.remove(os.path.join(self.app, "assets/privacy-policy.md"))
        self.commit()
        self.checked = None
        self.assertEqual(len(self.wrong()), 3)

    def test_no_answer_from_github_stops_it(self):
        def ask(path):
            raise subprocess.CalledProcessError(1, "gh")
        with self.assertRaises(subprocess.CalledProcessError):
            release_check.before(self.app, "v0.2.0", ask, "sanguity/sanguity-app", "false", self.engine)


def newest(name):
    return max(glob.glob(os.path.join(os.environ.get("ANDROID_HOME") or "none", "build-tools", "*", name)), default=None, key=release_check.numbers)


def java(name):
    home = os.environ.get("JAVA_HOME")
    return os.path.join(home, "bin", name) if home else shutil.which(name)


ANDROID_JAR = next(iter(glob.glob(os.path.join(os.environ.get("ANDROID_HOME") or "none", "platforms", "*", "android.jar"))), None)
MANIFEST = """<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="{package}" android:versionCode="{code}"
  android:versionName="{name}"><uses-sdk android:minSdkVersion="28"/><uses-permission android:name="android.permission.RECORD_AUDIO"/><application/></manifest>"""


@unittest.skipUnless(os.environ.get("CI") or newest("apksigner") and ANDROID_JAR and java("jarsigner"), "needs the Android SDK and Java")
class Signing(unittest.TestCase):
    """With Android's own tools and real, tiny apps. GitHub has them, so there it's never left out."""
    @classmethod
    def setUpClass(cls):
        temporary = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temporary.cleanup)
        cls.keys = temporary.name
        for name, owner in (("ours", "CN=Test"), ("other", "CN=Other"), ("debug", "C=US, O=Android, CN=Android Debug")):
            subprocess.run([java("keytool"), "-genkeypair", "-alias", "sanguity", "-keyalg", "RSA", "-keysize", "2048", "-validity", "30",
                            "-storetype", "PKCS12", "-keystore", f"{cls.keys}/{name}", "-storepass", PASSWORD, "-dname", owner],
                           check=True, capture_output=True)

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.place = temporary.name
        self.unsigned, self.signed, self.runner = (os.path.join(self.place, n) for n in ("unsigned", "signed", "runner"))
        os.mkdir(self.unsigned)
        os.mkdir(self.runner)
        self.named = os.path.join(self.place, "release-key.txt")
        self.name_key("ours")
        self.apps("0.2.0", 5)
        self.watch()

    def name_key(self, key):
        said = subprocess.run([java("keytool"), "-list", "-v", "-keystore", f"{self.keys}/{key}", "-storepass", PASSWORD],
                              check=True, capture_output=True, text=True).stdout
        with open(self.named, "w") as f:
            f.write(re.search(r"SHA256: ([0-9A-F:]+)", said)[1] + "\n")

    def apps(self, name, code, package="com.sanguity.app"):
        for abi in ("arm64-v8a", "x86_64"):
            manifest = os.path.join(self.place, "AndroidManifest.xml")
            with open(manifest, "w") as f:
                f.write(MANIFEST.format(package=package, code=code, name=name))
            subprocess.run([newest("aapt2"), "link", "--manifest", manifest, "-I", ANDROID_JAR, "-o",
                            f"{self.unsigned}/sanguity-{name}-{abi}.apk"], check=True, capture_output=True)
        with zipfile.ZipFile(f"{self.unsigned}/sanguity-{name}.aab", "w") as z:
            z.writestr("BundleConfig.pb", "made up")

    def watch(self):
        """The tools, each writing down first what it was started with."""
        self.seen = os.path.join(self.place, "seen")
        self.env = {**os.environ, "JAVA_HOME": f"{self.place}/java", "ANDROID_HOME": f"{self.place}/android", "RUNNER_TEMP": self.runner}
        # keytool and jarsigner find the rest of Java beside themselves; apksigner finds it by JAVA_HOME
        home = os.path.dirname(os.path.dirname(os.path.realpath(java("keytool"))))
        for real, watched in ((java("keytool"), "java/bin/keytool"), (java("jarsigner"), "java/bin/jarsigner"),
                              (newest("apksigner"), "android/build-tools/1.0.0/apksigner")):
            path = os.path.join(self.place, watched)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w") as f:
                f.write(f'#!/bin/bash\n{{ echo "$0 $*"; env; }} >> "{self.seen}"\nJAVA_HOME="{home}" PATH="{home}/bin:$PATH" exec "{real}" "$@"\n')
            os.chmod(path, 0o755)

    def sign(self, key="ours", password=PASSWORD, held=None):
        if held is None:
            with open(f"{self.keys}/{key}", "rb") as f:
                held = base64.encodebytes(f.read()).decode()   # in lines, as some programs write it
        self.held = held
        return subprocess.run(["bash", f"{ROOT}/scripts/sign_release.sh", self.unsigned, self.signed, self.named], text=True, capture_output=True,
                              env={**self.env, "RELEASE_KEY": held, "RELEASE_KEY_PASSWORD": password})

    def nothing_left(self, done):
        """Nothing of the key in what the tools were started with, in what was said, or on the disk."""
        with contextlib.suppress(FileNotFoundError):
            with open(self.seen) as f:
                seen = f.read()
            self.assertNotIn(PASSWORD, seen)
            self.assertNotIn("RELEASE_KEY", seen)
            self.assertNotIn(self.held.split("\n")[0] or "none", seen)
        self.assertNotIn(PASSWORD, done.stdout + done.stderr)
        self.assertEqual(os.listdir(self.runner), [])

    def refused(self, done, *words):
        self.assertNotEqual(done.returncode, 0)
        for word in words:
            self.assertIn(word, done.stderr)
        self.nothing_left(done)
        self.assertEqual(os.listdir(self.signed) if os.path.isdir(self.signed) else [], [])

    def wrong(self, tag="v0.2.0", code=5):
        with open(self.named) as f:
            return release_check.signed(self.signed, tag, code, release_check.fingerprint(f.read()))

    def test_signed_with_the_key(self):
        done = self.sign()
        self.assertEqual(done.returncode, 0, done.stderr)
        self.nothing_left(done)
        self.assertEqual(sorted(os.listdir(self.signed)), release_check.names("v0.2.0"))
        self.assertEqual(self.wrong(), [])

    def test_no_key_no_password_or_not_a_key(self):
        self.refused(self.sign(held=""), "RELEASE_KEY", "docs/releasing.md")
        self.refused(self.sign(password=""), "RELEASE_KEY_PASSWORD", "docs/releasing.md")
        self.refused(self.sign(held="not a key!"), "RELEASE_KEY", "docs/releasing.md")
        self.refused(self.sign(password="another password"), "RELEASE_KEY_PASSWORD")

    def test_ended_in_the_middle(self):
        with open(f"{self.place}/android/build-tools/1.0.0/apksigner", "w") as f:
            f.write(f'#!/bin/bash\nls "{self.runner}"/*/key > "{self.place}/was-there"\nkill -TERM $PPID\n')
        done = self.sign()
        self.assertGreater(os.path.getsize(f"{self.place}/was-there"), 0)
        self.refused(done)

    def test_another_key_signs_nothing(self):
        self.refused(self.sign("other"), "release-key.txt")

    def test_the_debug_key_is_for_tests_only(self):
        self.name_key("debug")
        self.assertEqual(self.sign("debug").returncode, 0)
        wrong = self.wrong()
        self.assertEqual(len(wrong), 3)
        self.assertIn("debug key", wrong[0])
        shutil.rmtree(self.signed)
        shutil.rmtree(self.unsigned)
        os.mkdir(self.unsigned)
        self.apps("0.2.0-test", 5)
        self.assertEqual(self.sign("debug").returncode, 0)
        self.assertEqual(self.wrong("v0.2.0-test"), [])

    def test_a_file_signed_with_another_key(self):
        self.sign("ours")
        self.name_key("other")
        wrong = self.wrong()
        self.assertEqual(len(wrong), 3)
        for sentence in wrong:
            self.assertIn("another key", sentence)

    def test_a_bundle_that_was_signed_before(self):
        """jarsigner adds its signature to the ones that are there."""
        bundle = f"{self.unsigned}/sanguity-0.2.0.aab"
        subprocess.run([java("jarsigner"), "-keystore", f"{self.keys}/debug", "-storepass", PASSWORD, "-sigfile", "DEBUG", bundle, "sanguity"],
                       check=True, capture_output=True)
        self.assertEqual(self.sign().returncode, 0)
        self.assertEqual(len(self.wrong()), 1)

    def test_files_that_arent_signed_or_were_changed(self):
        shutil.copytree(self.unsigned, self.signed)
        self.assertEqual(len(self.wrong()), 3)
        shutil.rmtree(self.signed)
        self.sign()
        with zipfile.ZipFile(f"{self.signed}/sanguity-0.2.0.aab", "a") as z:
            z.writestr("more", "put in afterwards")
        self.assertEqual(len(self.wrong()), 1)

    def test_a_file_too_few_or_too_many(self):
        self.sign()
        os.rename(f"{self.signed}/sanguity-0.2.0.aab", f"{self.signed}/else.aab")
        self.assertIn("sanguity-0.2.0.aab", self.wrong()[0])

    def test_another_app_or_version(self):
        # 2005 is what Flutter makes of 5 for arm64-v8a if it isn't told to leave it
        for name, code, package in (("0.2.0", 6, "com.sanguity.app"), ("0.2.0", 2005, "com.sanguity.app"), ("0.2.0", 5, "com.example.app")):
            shutil.rmtree(self.signed, ignore_errors=True)
            self.apps(name, code, package)
            self.sign()
            self.assertEqual(len(self.wrong()), 2)


    def test_the_signatures_alone(self):
        """As the job that had the key looks at them: without Android's own programs opening the files."""
        self.apps("0.2.0", 6)
        self.sign()
        with mock.patch.object(release_check, "other_app", side_effect=AssertionError("opened")):
            self.assertEqual(self.wrong(code=None), [])
            self.name_key("other")
            self.assertEqual(len(self.wrong(code=None)), 3)

    def bundle(self, *more, app="sanguity-0.2.0-arm64-v8a.apk"):
        """A made-up bundle, and what stands in for bundletool: it makes the app file given of it."""
        with zipfile.ZipFile(f"{self.unsigned}/sanguity-0.2.0.aab", "w") as z:
            for name in ("BundleConfig.pb", "base/manifest/AndroidManifest.xml", *more):
                z.writestr(name, "made up")
        self.of_bundle = f"{self.unsigned}/{app}"

    def built(self, walls=None, source=True):
        """walls: what check_apk.sh is made to say, or None for the real one. source: the same of check_source.sh, which would fetch it all."""
        real = release_check.ask_tool
        self.compared = []

        def ask(*words):
            if "build-apks" in words:
                with zipfile.ZipFile(words[-1].removeprefix("--output="), "w") as z:
                    z.write(self.of_bundle, "universal.apk")
                return True, "", 0
            if words[0] == "bash" and words[1].endswith("/check_source.sh"):
                self.compared.append([os.path.basename(path) for path in words[2:] if os.path.isfile(path)])
                return source, "  FAIL: ::error::one.pyc isn't what its source makes", 0
            if walls is not None and words[0] == "bash":
                return walls, "::set-output name=sums::x\n:::error:::x\n##[error]x ###[add-path]x", 0
            return real(*words)
        self.out = io.StringIO()
        with (mock.patch.object(release_check, "ask_tool", ask), mock.patch.dict(os.environ, BUNDLETOOL="bundletool.jar"),
              contextlib.redirect_stdout(self.out)):
            return release_check.built(self.unsigned, "v0.2.0", 5)

    def test_built_as_meant(self):
        self.bundle()
        self.assertEqual(self.built(walls=True), [])
        self.assertEqual(self.compared, [["sanguity-0.2.0-arm64-v8a.apk", "sanguity-0.2.0-x86_64.apk", "universal.apk"]])
        for order in ("::", "##["):   # what a file says can't give GitHub an order, in either way of writing one
            self.assertNotIn(order, self.out.getvalue())

    def test_built_of_something_else_than_its_source(self):
        self.bundle()
        wrong = self.built(walls=True, source=False)
        self.assertEqual(len(wrong), 1, wrong)
        self.assertIn("source", wrong[0])
        self.assertIn("one.pyc isn't what its source makes", self.out.getvalue())

    def test_built_without_the_walls(self):
        """The real check_apk.sh, on apps that ask for the microphone."""
        self.bundle()
        wrong = self.built()
        self.assertEqual([sentence.split()[0] for sentence in wrong], release_check.names("v0.2.0"))
        for sentence in wrong:
            self.assertIn("walls", sentence)
        self.assertIn("android.permission.RECORD_AUDIO", self.out.getvalue())
        # And its list of licences is looked at too, in each of the files
        self.assertEqual(self.out.getvalue().count("assets/licences.json isn't in it"), len(wrong))

    def test_built_as_another_app_or_version(self):
        shutil.copy(f"{self.unsigned}/sanguity-0.2.0-x86_64.apk", f"{self.place}/right")
        self.apps("0.2.0", 2005)
        shutil.copy(f"{self.place}/right", f"{self.unsigned}/sanguity-0.2.0-x86_64.apk")
        self.bundle()
        wrong = self.built(walls=True)
        self.assertEqual([sentence.split()[0] for sentence in wrong], ["sanguity-0.2.0-arm64-v8a.apk", "sanguity-0.2.0.aab"])

    def test_built_a_bundle_with_a_second_part_or_none(self):
        self.bundle("more/manifest/AndroidManifest.xml")
        self.assertIn("one part", self.built(walls=True)[0])
        with open(f"{self.unsigned}/sanguity-0.2.0.aab", "w") as f:
            f.write("not a bundle")
        self.assertIn("one part", self.built(walls=True)[0])

    def test_built_a_bundle_with_other_files_for_some_phones(self):
        """The app made of it for every phone at once has none of those."""
        app = f"{self.unsigned}/sanguity-0.2.0-arm64-v8a.apk"
        with zipfile.ZipFile(app, "a") as z:
            z.writestr("assets/reader/one.pyc", "one")
            z.writestr("classes.dex", "Kotlin")
        same = {"base/assets/reader/one.pyc": "one", "base/dex/classes.dex": "Kotlin", "base/resources.pb": "the app has it in another form"}
        for more, seen in (({}, None), ({"base/assets/reader#tcf_astc/one.pyc": "two"}, "reader#tcf_astc/one.pyc"),
                           ({"base/assets/reader/one.pyc": "two"}, "reader/one.pyc"), ({"base/lib/arm64-v8a/libmore.so": "more"}, "libmore.so"),
                           ({"base/dex/classes2.dex": "more"}, "classes2.dex"), ({"base/root/more": "more"}, "root/more"), ({"base/else/more": "more"}, "else/more")):
            self.bundle()
            with zipfile.ZipFile(f"{self.unsigned}/sanguity-0.2.0.aab", "a") as z:
                for name, said in (same | more).items():
                    z.writestr(name, said)
            with self.subTest(seen):
                wrong = self.built(walls=True)
                self.assertEqual(len(wrong), 1 if seen else 0, wrong)
                if seen:
                    self.assertIn("some phones", wrong[0])
                    self.assertIn(seen, self.out.getvalue())

    def test_built_a_file_too_many(self):
        self.bundle()
        with open(f"{self.unsigned}/more.apk", "w"):
            self.assertIn("nothing else", self.built(walls=True)[0])

    def test_only_the_files_that_were_looked_at(self):
        checked = release_check.sums(self.unsigned, "v0.2.0")
        self.assertEqual(sorted(json.loads(checked)), release_check.names("v0.2.0"))
        self.assertNotIn("\n", checked)
        self.assertEqual(release_check.same(self.unsigned, "v0.2.0", checked), [])
        for nothing in (None, "", "{}"):
            self.assertEqual(len(release_check.same(self.unsigned, "v0.2.0", nothing)), 1)
        with open(f"{self.unsigned}/sanguity-0.2.0-x86_64.apk", "ab") as f:
            f.write(b"x")
        self.assertIn("nothing was signed", release_check.same(self.unsigned, "v0.2.0", checked)[0])

    def test_a_file_put_beside_them_is_noticed(self):
        checked = release_check.sums(self.unsigned, "v0.2.0")
        with open(f"{self.unsigned}/more.apk", "w"):
            self.assertEqual(len(release_check.same(self.unsigned, "v0.2.0", checked)), 1)


class Words(unittest.TestCase):
    def test_the_notes(self):
        with tempfile.TemporaryDirectory() as place:
            for name in release_check.names("v0.2.0") + release_check.names("v0.2.0-test"):
                with open(f"{place}/{name}", "w") as f:
                    f.write(name)
            notes = release_check.notes(place, "v0.2.0", "ab" * 32, "c" * 40, "d" * 40)
            tests = release_check.notes(place, "v0.2.0-test", "ab" * 32, "c" * 40, "d" * 40)
        for word in ("sanguity-0.2.0-arm64-v8a.apk", "ab" * 32, "c" * 40, "sanguity-app/tree/" + "d" * 40, "Make a backup", "SHA256SUMS", "not a medical device"):
            self.assertIn(word, notes)
        self.assertNotIn("a test version", notes)
        self.assertIn("An update goes over the app you have, and your records stay.\n\n## If Android refuses", notes)
        self.assertEqual(len(re.findall(r"^(?:- |\d\. )", notes, re.M)), 6)
        self.assertIn("a test version", tests)

    def test_what_is_said_of_a_stop(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(release_check.say(["One.", "Two."]), 1)
            self.assertEqual(release_check.say([]), 0)
        self.assertEqual(out.getvalue().count("STOP: "), 2)


CHECKOUT = "actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1"
UPLOAD = "actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9"
DOWNLOAD = "actions/download-artifact@9000827ccba6bdab643e8b6fd33ac0654aef8333"
CHECKED_COMMIT = {"uses": CHECKOUT, "with": {"persist-credentials": False, "ref": "${{ needs.check.outputs.commit }}"}}
GONE = {"if": "steps.files.outcome != 'success'", "run": """\
echo "::error::STOP: The files from the job before couldn't be fetched. GitHub keeps the unsigned ones for 30 days and the signed ones for one. Choose Re-run all jobs, which builds them again."
exit 1
"""}


def fetch(name):
    return [{"id": "files", "continue-on-error": True, "uses": DOWNLOAD, "with": {"name": name, "path": name}}, GONE]


def keep(name, days):
    return {"uses": UPLOAD, "with": {"name": name, "path": f"{name}/", "if-no-files-found": "error", "retention-days": days}}


def job(minutes, permissions, steps, **more):
    return {"runs-on": "ubuntu-latest", "timeout-minutes": minutes, "permissions": permissions, "steps": steps, **more}


def of_the_checks(name):
    """A step that release.yml must have as check.yml has it."""
    jobs = yaml.safe_load(text(".github", "workflows", "check.yml"))["jobs"]
    return next({"run": step["run"]} for said in jobs.values() for step in said["steps"] if step.get("name", "").startswith(name))


# All of release.yml but its words for people. Whoever changes a wall there has to change it here too, and says so by that
JOBS = {
    "check": job(10, {"contents": "read", "actions": "read"}, [
        {"uses": CHECKOUT, "with": {"persist-credentials": False, "fetch-depth": 0}},
        {"run": 'python3 -I scripts/release_check.py before "$TAG"', "env": {
            "GH_TOKEN": "${{ github.token }}", "KEY_OUTSIDE": "${{ secrets.RELEASE_KEY != '' || secrets.RELEASE_KEY_PASSWORD != '' }}"}},
        {"id": "commit", "run": 'echo "commit=$(git rev-parse HEAD)" >> "$GITHUB_OUTPUT"'},
    ], outputs={"commit": "${{ steps.commit.outputs.commit }}"}),
    "build": job(60, {"contents": "read"}, [
        CHECKED_COMMIT,
        of_the_checks("Install Flutter"),
        {"run": "bash scripts/fetch_engine.sh"},
        {"run": "bash scripts/package_python.sh Android"},
        {"run": "bash scripts/build_tesseract.sh Android"},
        {"run": """\
source scripts/env.sh
# The same version code in every file: a phone can then go from any of them to any newer one, Google Play's too
flutter build apk --release --split-per-abi --target-platform android-arm64,android-x64 -P unsigned=true -P force-version-code-ignoring-abi=true
flutter build appbundle --release --target-platform android-arm64,android-x64 -P unsigned=true
mkdir unsigned
for kind in arm64-v8a x86_64; do
  cp "build/app/outputs/flutter-apk/app-$kind-release.apk" "unsigned/sanguity-${TAG#v}-$kind.apk"
done
cp build/app/outputs/bundle/release/app-release.aab "unsigned/sanguity-${TAG#v}.aab"
"""},
        keep("unsigned", 30),
    ], needs="check"),
    "look": job(15, {"contents": "read"}, [
        CHECKED_COMMIT,
        *fetch("unsigned"),
        of_the_checks("Get bundletool"),
        {"id": "look", "run": 'python3 -I scripts/release_check.py built "$TAG" unsigned'},
    ], needs=["check", "build"], outputs={"sums": "${{ steps.look.outputs.sums }}"}),
    "sign": job(20, {"contents": "read"}, [
        CHECKED_COMMIT,
        *fetch("unsigned"),
        {"run": 'python3 -I scripts/release_check.py same "$TAG" unsigned', "env": {"SUMS": "${{ needs.look.outputs.sums }}"}},
        {"run": "bash scripts/sign_release.sh unsigned signed android/release-key.txt", "env": {
            "RELEASE_KEY": "${{ secrets.RELEASE_KEY }}", "RELEASE_KEY_PASSWORD": "${{ secrets.RELEASE_KEY_PASSWORD }}"}},
        {"if": "always()", "run": 'rm -rf "$RUNNER_TEMP"/signing.*'},
        {"run": 'python3 -I scripts/release_check.py signatures "$TAG" signed'},
        keep("signed", 1),
    ], needs=["check", "look"], environment="release"),
    "draft": job(10, {"contents": "write", "actions": "write"}, [
        CHECKED_COMMIT,
        *fetch("signed"),
        {"run": 'python3 -I scripts/release_check.py signed "$TAG" signed'},
        {"run": """\
stop() { echo "::error::$1"; exit 1; }
[ "$(gh api "repos/$GITHUB_REPOSITORY/commits/refs/tags/$TAG" --jq .sha)" = "$COMMIT" ] ||
  stop "The tag $TAG was moved or deleted while this ran. Run the workflow for the new one."
drafts=$(gh api --paginate "repos/$GITHUB_REPOSITORY/releases?per_page=100" --jq '.[].tag_name')
! grep -qxF "$TAG" <<<"$drafts" ||
  stop "There's a release or a draft for $TAG already. If it's a draft you don't want, delete it, then run the whole workflow again."
python3 -I scripts/release_check.py notes "$TAG" signed > notes.md
(cd signed && sha256sum sanguity-* | tee SHA256SUMS)
kind=()
case $TAG in *-test) kind=(--prerelease) ;; esac
gh release create "$TAG" --draft --verify-tag --title "Sanguity ${TAG#v}" --notes-file notes.md "${kind[@]}" signed/*
""", "env": {"GH_TOKEN": "${{ github.token }}", "COMMIT": "${{ needs.check.outputs.commit }}"}},
        {"run": """\
for id in $(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID/artifacts" --jq '.artifacts[].id'); do
  gh api -X DELETE "repos/$GITHUB_REPOSITORY/actions/artifacts/$id"
done
""", "env": {"GH_TOKEN": "${{ github.token }}"}},
    ], needs=["check", "sign"]),
}


class Workflow(unittest.TestCase):
    """release.yml read as GitHub reads it, so that a comment doesn't count, and compared whole."""
    maxDiff = None

    def setUp(self):
        self.said = yaml.safe_load(text(".github", "workflows", "release.yml"))
        for said in self.said["jobs"].values():
            for step in said["steps"]:
                step.pop("name", None)

    def test_when_it_runs_and_with_what(self):
        checks = yaml.safe_load(text(".github", "workflows", "check.yml"))["env"]
        self.assertEqual({key: said for key, said in self.said.items() if key != "jobs"}, {
            "name": "Release", True: {"push": {"tags": ["v*"]}}, "permissions": {},   # YAML takes the word on for a yes
            "concurrency": {"group": "release", "cancel-in-progress": False}, "env": {**checks, "TAG": "${{ github.ref_name }}"}})

    def test_its_jobs(self):
        self.assertEqual(list(self.said["jobs"]), list(JOBS))
        for name, said in self.said["jobs"].items():
            with self.subTest(name):
                self.assertEqual(said, JOBS[name])

    def test_actions_are_pinned_as_in_the_checks(self):
        checks = text(".github", "workflows", "check.yml")
        for action in re.findall(r"uses: (.*)", text(".github", "workflows", "release.yml")):
            self.assertRegex(action, r"@[0-9a-f]{40} # v")
            self.assertIn(action, checks)

    def test_the_app_for_practice_is_kept_for_a_day(self):
        """Anybody with an account at GitHub can download it. It has the number for Epic's practice server, and no other build has."""
        kept = []
        for name, said in yaml.safe_load(text(".github", "workflows", "check.yml"))["jobs"].items():
            uses = [step for step in said["steps"] if "EPIC_" in json.dumps(step)]
            if uses:
                kept.append((name, [step["with"].get("retention-days") for step in said["steps"] if step.get("uses") == UPLOAD]))
        self.assertEqual(kept, [("practice", [1])])


if __name__ == "__main__":
    unittest.main()
