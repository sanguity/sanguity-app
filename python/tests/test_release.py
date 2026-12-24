"""What stops a release (scripts/release_check.py), the signing (scripts/sign_release.sh) with keys made for the test, and that
the workflow shows the key to nothing else. Without GitHub: its answers are made up here, and the repositories are small ones."""
import base64, contextlib, glob, io, os, re, shutil, subprocess, sys, tempfile, unittest, zipfile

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

    def wrong(self, tag="v0.2.0"):
        return release_check.before(self.app, tag, self.ask, "sanguity/sanguity-app", self.engine)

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
            release_check.before(self.app, "v0.2.0", ask, "sanguity/sanguity-app", self.engine)


def newest(name):
    return max(glob.glob(os.path.join(os.environ.get("ANDROID_HOME") or "none", "build-tools", "*", name)), default=None, key=release_check.numbers)


def java(name):
    home = os.environ.get("JAVA_HOME")
    return os.path.join(home, "bin", name) if home else shutil.which(name)


ANDROID_JAR = next(iter(glob.glob(os.path.join(os.environ.get("ANDROID_HOME") or "none", "platforms", "*", "android.jar"))), None)
MANIFEST = """<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="{package}" android:versionCode="{code}"
  android:versionName="{name}"><uses-sdk android:minSdkVersion="28"/><application/></manifest>"""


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
        for abi, more in (("arm64-v8a", 2000), ("x86_64", 4000)):
            manifest = os.path.join(self.place, "AndroidManifest.xml")
            with open(manifest, "w") as f:
                f.write(MANIFEST.format(package=package, code=code + more, name=name))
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
        for name, code, package in (("0.2.0", 6, "com.sanguity.app"), ("0.2.0", 5, "com.example.app")):
            shutil.rmtree(self.signed, ignore_errors=True)
            self.apps(name, code, package)
            self.sign()
            self.assertEqual(len(self.wrong()), 2)


class Words(unittest.TestCase):
    def test_the_notes(self):
        with tempfile.TemporaryDirectory() as place:
            for name in release_check.names("v0.2.0") + release_check.names("v0.2.0-test"):
                with open(f"{place}/{name}", "w") as f:
                    f.write(name)
            notes = release_check.notes(place, "v0.2.0", "ab" * 32, "c" * 40)
            tests = release_check.notes(place, "v0.2.0-test", "ab" * 32, "c" * 40)
        for word in ("sanguity-0.2.0-arm64-v8a.apk", "ab" * 32, "c" * 40, "Make a backup", "SHA256SUMS", "not a medical device"):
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


class Workflow(unittest.TestCase):
    """The walls inside release.yml, so that a later change to it can't take one down unseen."""
    def setUp(self):
        self.all = text(".github", "workflows", "release.yml")
        jobs = re.split(r"^  (\w+):.*\n", self.all.split("\njobs:\n")[1], flags=re.M)[1:]
        self.jobs = dict(zip(jobs[::2], jobs[1::2], strict=True))
        self.assertEqual(list(self.jobs), ["check", "build", "sign", "draft"])

    def test_the_key_is_in_one_step_of_one_job(self):
        self.assertEqual({job for job, said in self.jobs.items() if "secrets" in said}, {"sign"})
        self.assertNotIn("secrets", self.all.split("\njobs:\n")[0])
        self.assertEqual({job for job, said in self.jobs.items() if "environment:" in said}, {"sign"})
        steps = re.split(r"^      - ", self.jobs["sign"], flags=re.M)
        with_key = [step for step in steps if "secrets" in step]
        self.assertEqual(len(with_key), 1)
        self.assertEqual(re.findall(r"run: (.*)", with_key[0]), ["bash scripts/sign_release.sh unsigned signed android/release-key.txt"])

    def test_only_githubs_own_actions_where_the_key_is_and_no_builder(self):
        for action in re.findall(r"uses: (\S+)", self.jobs["sign"]):
            self.assertTrue(action.startswith("actions/"), action)
        for word in ("flutter", "gradle", "pip", "uv ", "setup"):
            self.assertNotIn(word, self.jobs["sign"].lower())

    def test_only_the_draft_may_write(self):
        self.assertIn("\npermissions: {}\n", self.all)
        self.assertEqual({job for job, said in self.jobs.items() if "contents: write" in said}, {"draft"})

    def test_it_never_publishes(self):
        self.assertIn("gh release create", self.jobs["draft"])
        self.assertIn("--draft", self.jobs["draft"])
        self.assertNotIn("release edit", self.all)

    def test_actions_are_pinned_as_in_the_checks(self):
        checks = text(".github", "workflows", "check.yml")
        for action in re.findall(r"uses: (.*)", self.all):
            self.assertRegex(action, r"@[0-9a-f]{40} # v")
            self.assertIn(action, checks)

    def test_flutter_is_the_one_of_the_checks(self):
        checks = text(".github", "workflows", "check.yml")
        for name in ("FLUTTER_VERSION", "FLUTTER_COMMIT"):
            self.assertEqual(re.findall(rf"{name}: (.*)", self.all), re.findall(rf"{name}: (.*)", checks))


if __name__ == "__main__":
    unittest.main()
