"""What may be released, and whether what was signed is what was meant. Run by .github/workflows/release.yml; docs/releasing.md
tells it as a person needs it. It never sees the key.

    python3 -I scripts/release_check.py before <tag>             before anything is built: is there a reason to stop?
    python3 -I scripts/release_check.py built <tag> <folder>     are the files the app and version meant, with its walls, and is
                                                                 their Python what its source makes? Then it writes their checksums
                                                                 for the jobs after it
    python3 -I scripts/release_check.py same <tag> <folder>      are they still those, by the checksums in $SUMS?
    python3 -I scripts/release_check.py signatures <tag> <folder>   are they signed with the key? Only that, for the job that had it:
                                                                 GitHub's program there still knows the key, so nothing else opens them
    python3 -I scripts/release_check.py signed <tag> <folder>    are they signed with the key, and the app and version meant?
    python3 -I scripts/release_check.py notes <tag> <folder>     the release's notes, printed

Each reason is a sentence that says what to do. All of them are said at once, not the first only."""
import glob, hashlib, json, os, re, subprocess, sys, tempfile, zipfile

APP = "com.sanguity.app"
ENGINE = "https://github.com/sanguity/sanguity"
REPOSITORY = "https://github.com/sanguity/sanguity-app"
KEY_FILE = "android/release-key.txt"
POLICY = "assets/privacy-policy.md"
VERSION = r"\d+\.\d+\.\d+(?:-test)?"
KINDS = ("arm64-v8a", "x86_64")


def is_test(version):
    return version.endswith("-test")


def version_in(pubspec):
    """("1.2.3", 4) of "version: 1.2.3+4", or None."""
    found = re.search(rf"^version: *({VERSION})\+(\d+) *(?:#.*)?$", pubspec, re.M)
    return (found[1], int(found[2])) if found else None


def fingerprint(said):
    """The certificate's SHA-256 as 64 small letters and digits, from the way keytool writes it, or None."""
    plain = said.strip().replace(":", "").lower()
    return plain if re.fullmatch(r"[0-9a-f]{64}", plain) else None


def read(root, name):
    try:
        with open(os.path.join(root, name), encoding="utf-8") as f:
            return f.read()
    except FileNotFoundError:
        return ""


def git(root, *words):
    return subprocess.run(["git", "-C", root, *words], check=True, stdout=subprocess.PIPE, text=True).stdout.strip()


def github(path):
    """GitHub's answer, None if there's no such thing. Anything else that goes wrong stops the release."""
    done = subprocess.run(["gh", "api", path], capture_output=True, text=True)
    if done.returncode and "HTTP 404" in done.stderr:
        return None
    if done.returncode:
        sys.exit(f"STOP: GitHub didn't answer a question about the release. Run this job again. It said: {done.stderr.strip()}")
    return json.loads(done.stdout)


# Before anything is built

def code_that_rises(root, tag, code):
    """Every tag counts, a test's too: a phone that has that app takes no lower code."""
    last, highest = "", 0
    for other in git(root, "tag", "--list", "v*").splitlines():
        if other == tag or not git(root, "ls-tree", f"refs/tags/{other}", "pubspec.yaml"):
            continue
        found = re.search(r"^version:.*\+(\d+)", git(root, "show", f"refs/tags/{other}:pubspec.yaml"), re.M)
        if found and int(found[1]) > highest:
            last, highest = other, int(found[1])
    if code <= highest:
        return (f"The version code is +{code}, and {last} had +{highest}: phones take an update only if it's higher. Write "
                f"+{highest + 1} or more in pubspec.yaml's version, and tag the commit that has it.")


def released_engine(commit, ask, engine):
    names = {r["tag_name"] for r in ask("repos/sanguity/sanguity/releases?per_page=100") or [] if not r["draft"] and not r["prerelease"]}
    commits = {}
    for line in git(".", "ls-remote", "--tags", engine).splitlines():
        found, ref = line.split("\t")
        name = ref.removeprefix("refs/tags/")
        if name.endswith("^{}") or name not in commits:   # a tag with words of its own has the commit in a second line
            commits[name.removesuffix("^{}")] = found
    if commit not in {commits[name] for name in names if name in commits}:
        return ("engine.txt names a commit that isn't a release of sanguity/sanguity. Put a release's commit there, or, for a "
                "version only testers get, let the version in pubspec.yaml and the tag end in -test.")


def green_checks(commit, ask, repository):
    path = f"repos/{repository}/actions/workflows/check.yml/runs?head_sha={commit}&event=push&branch=main&per_page=100"
    runs = [r for r in (ask(path) or {}).get("workflow_runs", []) if r["event"] == "push" and r["head_branch"] == "main"]
    if not runs:
        return ("GitHub's checks (Check) never ran for this commit on main. Tag the newest commit of a push or a merge into main, "
                "one with a green tick.")
    newest = max(runs, key=lambda r: r["run_number"])
    if newest["status"] != "completed":
        return "GitHub's checks (Check) of this commit are still running. Wait for the green tick, then run this job again."
    if newest["conclusion"] != "success":
        return (f"GitHub's checks (Check) of this commit ended with: {newest['conclusion']}. Run them again if they were cancelled or "
                "failed by chance, then this job; otherwise mend it and tag the commit that mends it.")


def asking_environment(ask, repository):
    rules = (ask(f"repos/{repository}/environments/release") or {}).get("protection_rules", [])
    if not any(r["type"] == "required_reviewers" and r.get("reviewers") for r in rules):
        return ("The GitHub environment \"release\" isn't there, or gives the key without asking anyone. Make it, with \"Required "
                "reviewers\" ticked and yourself in it (docs/releasing.md).")


def before(root, tag, ask, repository, key_outside, engine=ENGINE):
    """The reasons not to release the commit that's checked out in root, as sentences. key_outside: whether a job without the
    environment gets the key, "true" or "false"."""
    if not re.fullmatch("v" + VERSION, tag):
        return ["The tag isn't a version: it must look like v1.2.3, or v1.2.3-test for testers."]
    meant = version_in(read(root, "pubspec.yaml"))
    if not meant:
        return ["pubspec.yaml's version must look like \"version: 1.2.3+4\", or \"version: 1.2.3-test+4\" for testers."]
    version, code = meant
    commit = git(root, "rev-parse", "HEAD")
    wrong = []
    if tag != f"v{version}":
        wrong.append(f"The tag is {tag}, but pubspec.yaml says {version}. Delete the tag, then tag the commit whose pubspec.yaml has "
                     "the version you mean.")
    wrong.append(code_that_rises(root, tag, code))
    if not (is_test(tag) and is_test(version)):
        wrong.append(released_engine(read(root, "engine.txt").strip(), ask, engine))
        if not read(root, POLICY).strip():
            wrong.append(f"There's no privacy policy in {POLICY}. Add the approved text, or, for a version only testers get, let the "
                         "version in pubspec.yaml and the tag end in -test.")
    if not fingerprint(read(root, KEY_FILE)):
        wrong.append(f"{KEY_FILE} doesn't name a signing key yet. Make the key and put its certificate's SHA-256 fingerprint there: "
                     "docs/releasing.md says how.")
    if subprocess.run(["git", "-C", root, "merge-base", "--is-ancestor", commit, "refs/remotes/origin/main"]).returncode:
        wrong.append("The tag's commit isn't on main. Merge it first, then tag the commit on main.")
    wrong += [green_checks(commit, ask, repository), asking_environment(ask, repository)]
    if key_outside != "false":
        wrong.append("The key or its password is among the repository's or the organization's secrets, where every workflow gets it "
                     "and nobody is asked. Delete RELEASE_KEY and RELEASE_KEY_PASSWORD there: they belong only to the environment "
                     "\"release\" (docs/releasing.md).")
    return [reason for reason in wrong if reason]


# The files

def names(tag):
    version = tag.removeprefix("v")
    return sorted([f"sanguity-{version}.aab", *(f"sanguity-{version}-{kind}.apk" for kind in KINDS)])


def numbers(path):
    """For putting versions in order: 9.0.0 comes before 35.0.0."""
    return [int(n) for n in re.findall(r"\d+", path)]


def android(name):
    """One of the newest of Android's own build tools."""
    found = glob.glob(os.path.join(os.environ["ANDROID_HOME"], "build-tools", "*", name))
    return max(found, key=lambda path: numbers(os.path.basename(os.path.dirname(path))))


def java(name):
    home = os.environ.get("JAVA_HOME")
    return os.path.join(home, "bin", name) if home else name


def ask_tool(*words):
    """(whether it was content, what it printed, its exit status)"""
    done = subprocess.run(words, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace", env={**os.environ, "LC_ALL": "C"})
    return done.returncode == 0, done.stdout, done.returncode


def other_app(path, name, tag, code):
    """A sentence if an app file isn't the app, version and version code meant."""
    said = ask_tool(android("aapt2"), "dump", "badging", path)[1]
    if not said.startswith(f"package: name='{APP}' versionCode='{code}' versionName='{tag[1:]}' "):
        return f"{name} isn't {APP} {tag[1:]} with the version code {code}. Look at what the job \"build\" did before you tag again."


def right_files(folder, tag):
    if sorted(os.listdir(folder)) != names(tag) or not all(os.path.isfile(os.path.join(folder, name)) for name in names(tag)):
        return [f"The files must be {', '.join(names(tag))} and nothing else. Look at what the job \"build\" did before you tag again."]
    return []


def no_orders(said):
    """What a stranger's file says, for printing: GitHub takes ::word:: and ##[word] in what's printed for an order."""
    return re.sub(r":(?=:)", ": ", said).replace("##[", "# #[")


def built(folder, tag, code):
    """What's wrong with the files before they're signed: the job that built them ran other people's code, so its word isn't enough."""
    if wrong := right_files(folder, tag):
        return wrong
    here, apps = os.path.dirname(os.path.abspath(__file__)), []
    with tempfile.TemporaryDirectory() as place:
        for name in names(tag):
            path = os.path.join(folder, name)
            if name.endswith(".aab"):
                path = app_of_bundle(path, place)
            if not path:
                wrong.append(f"{name} isn't an app bundle with one part, \"base\". Look at what the job \"build\" did before you tag again.")
                continue
            apps.append(path)
            if name.endswith(".aab") and (other := other_in_bundle(os.path.join(folder, name), path)):
                print("".join(f"  FAIL: {no_orders(repr(file))} is in the bundle, but not in the app made of it, or not the same\n" for file in other[:40]))
                wrong.append(f"{name} has files that only some phones would get, or get another way, so nobody looked at them: the lines above that "
                             "begin with FAIL say which. Look at what the job \"build\" did before you tag again.")
            if other := other_app(path, name, tag, code):
                wrong.append(other)
            good, said, _ = ask_tool("bash", os.path.join(here, "check_apk.sh"), path)
            print(f"{name}:\n{no_orders(said)}")
            if not good:
                wrong.append(f"{name} hasn't the walls or the list of licences the app must have: the lines above that begin with FAIL say which. Mend that, "
                             "then tag the commit that has it.")
        good, said, _ = ask_tool("bash", os.path.join(here, "check_source.sh"), *apps) if apps else (True, "", 0)
        print(f"The Python in them (universal.apk is made of the bundle):\n{no_orders(said)}")
        if not good:
            wrong.append("The Python in the app files isn't what the source makes, or it couldn't be compared: the lines above that begin with FAIL say "
                         "what. If they only say that something couldn't be fetched, run this job again. Otherwise look at what the job \"build\" did, and "
                         "don't release these files.")
    return wrong


def app_of_bundle(path, place):
    """The app file a bundle makes for every kind of phone at once, so that the same checks can read it. None if it can't be made."""
    try:
        with zipfile.ZipFile(path) as z:   # a second part could have permissions of its own that this app file doesn't show
            if {n.split("/")[0] for n in z.namelist()} - {"BundleConfig.pb", "BUNDLE-METADATA", "META-INF"} != {"base"}:
                return None
        apks = os.path.join(place, "all.apks")
        good, said, _ = ask_tool(java("java"), "-jar", os.environ["BUNDLETOOL"], "build-apks", "--mode=universal", f"--bundle={path}", f"--output={apks}")
        if not good:
            print(no_orders(said))
            return None
        with zipfile.ZipFile(apks) as z:
            return z.extract("universal.apk", place)
    except zipfile.BadZipFile:
        return None


def other_in_bundle(bundle, app):
    """The names of a bundle's files that the app made of it for every phone at once doesn't have as they are. A bundle can keep some for
    phones of one kind, in folders with a # in their names, and that app has one kind only."""
    # What the app has in another form: the manifest, the screens' pictures and words, and what says how to divide it all
    changed = {"manifest", "res", "resources.pb", "assets.pb", "native.pb"}
    places = {"assets": "assets/", "lib": "lib/", "dex": "", "root": ""}
    other = []
    with zipfile.ZipFile(bundle) as whole, zipfile.ZipFile(app) as made:
        there = set(made.namelist())
        for info in whole.infolist():
            part, _, path = info.filename.partition("/")
            kind, _, name = path.partition("/")
            if part != "base" or info.is_dir() or kind in changed:
                continue
            name = places.get(kind, path) + name
            if kind not in places or name not in there or whole.read(info) != made.read(name):
                other.append(info.filename)
    return other


def sums(folder, tag):
    """The files' SHA-256, on one line."""
    found = {}
    for name in names(tag):
        with open(os.path.join(folder, name), "rb") as f:
            found[name] = hashlib.file_digest(f, "sha256").hexdigest()
    return json.dumps(found)


def same(folder, tag, checked):
    if right_files(folder, tag) or sums(folder, tag) != checked:
        return ["The files aren't the ones that were checked before you were asked, so nothing was signed. Choose Re-run all jobs. If it "
                "happens again, don't approve: something changes them on the way."]
    return []


def signers(path):
    """The fingerprints and owners of all who signed a file, or None if a signature is missing or doesn't hold."""
    if path.endswith(".apk"):
        good, said, _ = ask_tool(android("apksigner"), "verify", "--print-certs", path)
        prints, owners = r"certificate SHA-256 digest: (\S+)", r"certificate DN: (.*)"
    else:
        # 4: nobody vouches for the certificate, which is so for every Android key. A file put in afterwards would be 16
        good = ask_tool(java("jarsigner"), "-verify", "-strict", path)[2] in (0, 4)
        _, said, _ = ask_tool(java("keytool"), "-J-Duser.language=en", "-printcert", "-jarfile", path)
        prints, owners = r"SHA256: (\S+)", r"Owner: (.*)"
    found = {fingerprint(f) for f in re.findall(prints, said)}
    return (found, re.findall(owners, said)) if good and found else None


def signed(folder, tag, code, wanted):
    """What's wrong with the signed files, as sentences: one for a file at most. With code None only the signatures are looked at."""
    if wrong := right_files(folder, tag):
        return wrong
    for name in names(tag):
        path = os.path.join(folder, name)
        by = signers(path)
        if not by:
            wrong.append(f"{name} isn't signed, or was changed after it was. Run the whole workflow again.")
        elif by[0] != {wanted}:
            wrong.append(f"{name} is signed with another key than the one {KEY_FILE} names. Phones that have the app would refuse it: "
                         "put the right key into the environment \"release\" (docs/releasing.md).")
        elif not is_test(tag) and any("CN=Android Debug" in owner for owner in by[1]):
            wrong.append(f"{name} is signed with a debug key, which is only for versions that end in -test. Make a key of your own: "
                         "docs/releasing.md says how.")
        elif code is not None and name.endswith(".apk") and (other := other_app(path, name, tag, code)):
            wrong.append(other)
    return wrong


def notes(folder, tag, wanted, engine, commit):
    version = tag.removeprefix("v")
    sizes = {name: os.path.getsize(os.path.join(folder, name)) / 1e6 for name in names(tag)}
    apk, simulated = (f"sanguity-{version}-{kind}.apk" for kind in KINDS)
    test = "**This is a test version**, for people who agreed to try it. Keep a backup, and don't rely on it.\n\n" if is_test(tag) else ""
    said = f"""{test}**What's new:** (write this before you publish)

## Which file

- **{apk}** ({sizes[apk]:.0f} MB): for an Android phone, Android 9 and up.
- {simulated} ({sizes[simulated]:.0f} MB): for the few devices with an Intel processor, and simulated phones.
- sanguity-{version}.aab: for Google Play. A phone can't install it.

Open the file on the phone. Android asks once whether your browser or file app may install apps. An update goes over the app you
have, and your records stay.

## If Android refuses the update

Every version here is signed with the same key, and Android lets only that key's owner update the app. If it says the app conflicts
with one you have, yours was signed with another key: it's from elsewhere, or a build of your own. **Don't remove it yet: that deletes
your records.** Then:

1. In the app you have: Make a backup, and save it outside the app. If it has a password, make sure you know it.
2. Check that the file is where you saved it. Only then remove the app.
3. Install this one, choose "I have a backup" at its welcome, and pick the file.

## Checking what you got

`sha256sum -c SHA256SUMS --ignore-missing` compares the files with the sums here. `apksigner verify --print-certs {apk}` must name
this SHA-256 digest of the certificate:

`{wanted}`

The app is made from [this repository]({REPOSITORY}/tree/{commit}) at commit `{commit}`. The engine inside is [sanguity/sanguity]({ENGINE}/tree/{engine}) at commit `{engine}`.

Sanguity is not a medical device and does not diagnose, treat, cure, or prevent any medical condition. Ask a healthcare professional
about your health."""
    return re.sub(r"(?<!\n)\n(?![\n\d-])", " ", said)   # GitHub shows every end of a line in a release's notes


def say(wrong):
    for reason in wrong:
        print(f"STOP: {reason}")
        if os.environ.get("GITHUB_ACTIONS"):
            print(f"::error::{reason}")
    return 1 if wrong else 0


def main(what, tag, folder=None):
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    if what == "before":
        wrong = before(root, tag, github, os.environ["GITHUB_REPOSITORY"], os.environ.get("KEY_OUTSIDE"))
        if not wrong:
            print(f"Nothing stops {tag}.")
        return say(wrong)
    wanted, code = fingerprint(read(root, KEY_FILE)), version_in(read(root, "pubspec.yaml"))[1]
    if what == "built":
        wrong = built(folder, tag, code)
        if not wrong:
            print(f"sums={sums(folder, tag)}")
            if output := os.environ.get("GITHUB_OUTPUT"):
                with open(output, "a") as f:
                    f.write(f"sums={sums(folder, tag)}\n")
        return say(wrong)
    if what == "same":
        return say(same(folder, tag, os.environ.get("SUMS")))
    if what in ("signatures", "signed"):
        wrong = signed(folder, tag, code if what == "signed" else None, wanted)
        if not wrong:
            print(f"All of {tag} is signed with the key {KEY_FILE} names.")
        return say(wrong)
    if what == "notes":
        print(notes(folder, tag, wanted, read(root, "engine.txt").strip(), git(root, "rev-parse", "HEAD")))
        return 0
    return __doc__


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
