# Releasing the Android app

You push a tag. GitHub checks that nothing speaks against the release, builds the app, looks at what came out, asks you for a yes,
signs it, and leaves a **draft** that only people who may change this repository see. You look
at it, try it, and publish it yourself. Nothing here publishes.

- [Once: who can say yes](#once-who-can-say-yes)
- [Once: the signing key](#once-the-signing-key)
- [Once: the environment on GitHub](#once-the-environment-on-github)
- [Each release](#each-release)
- [When it stops](#when-it-stops)
- [If the key is lost, or stolen](#if-the-key-is-lost-or-stolen)
- [Building it yourself to compare](#building-it-yourself-to-compare)
- [Taking a newer version of a part](#taking-a-newer-version-of-a-part)
- [What is taken on trust](#what-is-taken-on-trust)
- [Google Play](#google-play)
- [iPhone](#iphone)

## Once: who can say yes

GitHub will hold the key and use it only after your yes. But **whoever holds a token of your account with the scope `repo` can say that
yes too, and can change the rule that asks**. That includes any program, and any AI agent, on a computer where `gh` is signed in as
you: `gh auth login` makes such a token. So do these four things, in this order, before there is a key.

1. **Two-factor login** on your account: your picture → **Settings → Password and authentication → Two-factor authentication**. Keep
   the recovery codes in your password manager and on paper.
2. **A smaller token for computers and agents.** Your picture → **Settings → Developer settings → Personal access tokens →
   Fine-grained tokens → Generate new token**:
   - Resource owner: `sanguity`. If it isn't in the list, the organization has to allow such tokens first, in its own settings.
   - Repository access: **Only select repositories**, the ones the computer works on.
   - Permissions, **Read and write**: Actions, Contents, Issues, Pull requests, Workflows. Nothing else, and above all **not
     Administration, Deployments, Environments or Secrets**: Deployments is what can say yes, the others can change the rule or the key.
   - An end date, and a note in your calendar.
3. **Take away the big ones.** On every computer that builds or runs agents: `gh auth logout`, then `gh auth login`, **Paste an
   authentication token**, and the new one. `gh auth status` must show a token that begins with `github_pat_`. Then on GitHub, go
   through three lists:
   - **Settings → Applications → Authorized OAuth Apps**: open each one, and revoke every app with full control of repositories. GitHub
     CLI is one; an editor or a program that keeps your git login can be others.
   - **Settings → Applications → Authorized GitHub Apps**: open each one, and revoke any that may write Administration or Deployments.
   - **Settings → Developer settings → Personal access tokens → Tokens (classic)**: delete each one with `repo`.

   A program that still has an old one stops working then: give it a smaller one too.
4. **A rule for the tags.** In this repository: **Settings → Rules → Rulesets → New ruleset → New tag ruleset**. Name it `releases`, set
   **Enforcement status** to **Active**, add the target `v*` (**Add target → Include by pattern**), tick **Restrict creations**,
   **Restrict updates** and **Restrict deletions**, and put only **Repository admin** into the bypass list. Now nobody else can make,
   move or delete such a tag. A token of your own account counts as you, the smaller one too: against that it's the yes that holds.

From then on say yes only in the browser, on a computer you trust.

## Once: the signing key

Android takes an update only if it's signed with the key of the version that's there, or with a new key that the old one vouches for. So
there's one key for all versions, it's made once, and it has to last for as long as the app does. It's a small file with a
password. Both stay with you: never in a chat, an email, or a repository.

First see to [who can say yes](#once-who-can-say-yes).

### 1. Make it, on your own computer

Use a computer on which no AI agent runs, and no other program that's signed in to GitHub as you: while the file is there, such a program
could read it. If you pause anywhere between here and the end of the environment's part, make the two copies first and delete the file
from the computer: then only the copies are left, and you go on from one of them.

You need `keytool`, which comes with Java. If typing `keytool` in a terminal (PowerShell on Windows) says it isn't found, install a
JDK from [adoptium.net](https://adoptium.net) and open a new terminal.

Think of a password first: 20 characters or more, only plain letters, digits and simple signs (no accents), made by your password
manager and saved there. Then go to a folder that isn't a repository and isn't copied to a cloud, and type this, on one line:

```
keytool -genkeypair -alias sanguity -keyalg RSA -keysize 4096 -validity 10000 -storetype PKCS12 -keystore sanguity-release.p12 -dname "CN=Sanguity"
```

It asks for the password twice (nothing shows while you type) and answers:

```
Generating 4,096 bit RSA key pair and self-signed certificate (SHA384withRSA) with a validity of 10,000 days
	for: CN=Sanguity
```

Now the folder has the file `sanguity-release.p12`: that's the key. 10,000 days are 27 years. `CN=Sanguity` is the owner's name that
anyone can read in the app; `sanguity` after `-alias` is what the workflow looks for, so keep it as it is.

### 2. Two copies, kept apart

Copy the file to two places that can't be lost together, such as a USB stick at home and one with someone you trust, or a password
manager that stores files. Keep the password in your password manager and on paper, not beside either copy.

Try each copy, with its own path. It asks for the password and must show one entry named `sanguity`:

```
keytool -list -keystore /path/to/the/copy/sanguity-release.p12
```

### 3. Tell the repository which key it is

```
keytool -list -v -keystore sanguity-release.p12 -alias sanguity
```

Among the answer is a line like `SHA256: 4C:71:EC:...`, 32 pairs. That's the certificate's fingerprint. It isn't secret: every app
file shows it. Put the pairs, without the word `SHA256:`, into [`android/release-key.txt`](../android/release-key.txt) in place of
`none yet`, as the file's only line, and merge that into `main`. From then on the workflow refuses any other key.

Put the same pairs into `https://sanguity.com/.well-known/assetlinks.json` too, **in place of** those of
[`android/test-key.txt`](../android/test-key.txt), before the first version is published: signing in to a hospital works on Android
only in an app whose key that file names, and the key of test builds mustn't stay there, as it's a secret of this whole repository. If
Google Play signs the app with a key of its own, that one's fingerprint belongs there as well (Play Console says it). Look at the file on the site before you publish: Android asks
for it when the app is installed. From then on the app for Epic's practice server isn't given the address any more.

## Once: the environment on GitHub

An environment keeps the key and gives it to a job only after a yes. Do this before you push a tag, on
the computer you made the key on.

1. In the repository on GitHub: **Settings → Environments → New environment**. Name it `release`.
2. Tick **Required reviewers**, add yourself, and save. Leave **Prevent self-review** off, since you push the tag and approve it too.
   Untick **Allow administrators to bypass configured protection rules**.
3. Under **Deployment branches and tags** choose **Selected branches and tags**, then **Add deployment branch or tag rule**, kind
   **Tag**, and write `v*`.
4. Under **Environment secrets** (not repository secrets: every workflow gets those) add two:
   - `RELEASE_KEY`: the key's file, written as text (base64). To get it onto the clipboard, in the folder that has the file:
     - Mac: `base64 -i sanguity-release.p12 | pbcopy`
     - Windows, in PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("$PWD\sanguity-release.p12")) | Set-Clipboard`
     - Linux: `base64 -w0 sanguity-release.p12`, then copy the long line it prints
   - `RELEASE_KEY_PASSWORD`: the password.

   A run can't see beforehand whether they're there: if one is missing or empty, it stops only after it has built and you have said yes.
5. Copy something else, so that the key isn't on the clipboard any more, and clear the clipboard's history if your computer keeps one.
   Close the terminal. Delete the file from the computer once both copies have opened.

GitHub never shows a secret again, not even to you: it isn't one of the two copies.

## Each release

1. In `pubspec.yaml` set the version, `version: 1.2.3+4`. The part after `+` is the version code: higher than in any tag before.
   A version for testers ends in `-test`: `version: 1.2.3-test+4`. It may have an engine that isn't released and no privacy policy yet.
   It's signed with the same key, so later versions go over it. The very first one should be such a test.
2. For any other version: `engine.txt` names the commit of a [released Sanguity](https://github.com/sanguity/sanguity/releases), and
   `assets/privacy-policy.md` has the approved privacy policy. Make the list of hospitals anew
   (`scripts/make_hospitals.py` says how), and look at the servers it says are new or gone. Then ask each machine in it whether it's
   still there, and make the list once more without those that don't answer, with `silent.txt` after `brands.json`:

   ```
   cut -sf3 scripts/hospitals.txt | sort -t/ -uk3,3 | while read -r server; do
     curl -so /dev/null --max-time 30 --retry 2 "$server/.well-known/smart-configuration" </dev/null || cut -d/ -f3 <<<"$server"
   done > silent.txt
   ```

   Anything a machine says counts as an answer. If more than some twenty don't, it's more likely your own network. What changes in
   the packed list, `assets/hospitals.Z`, can be read in `scripts/hospitals.txt`: look through it in the pull request, above all
   where an organisation has another server than before. The tests fail if the two don't say the same.
3. Merge that into `main` and wait until its **Check** has a green tick: up to an hour or so. GitHub cancels the checks of a commit on
   `main` when others are merged soon after it, so merge nothing else meanwhile. If they were cancelled: **Actions → Check**, that run,
   **Re-run all jobs**.
4. Tag that commit, with a `v` and the version without its `+` part:

   ```
   git fetch origin
   git tag v1.2.3 origin/main
   git push origin v1.2.3
   ```

   If something else was merged since, write the commit's number in place of `origin/main`.
5. On GitHub, under **Actions → Release**, the run first checks, builds and looks at what was built, about half an hour, then waits.
   GitHub sends you a mail. You have 30 days; after that, tag again. Before you say yes, look at the run's page:
   - **Who pushed the tag:** you, just now. If you didn't, reject it, and look into who has a token of yours.
   - **The commit** beside the tag's name: the one you tagged (`git rev-parse v1.2.3` prints it) and on `main`. A tag that was deleted and
     pushed again has the same name with another commit.
   - `check`, `build` and `look` have green ticks. `look` got the engine, the packages and Python once more, on a machine of its own, and
     compared the Python in the files with them: the app's own, the engine's, the packages' and Python's. It doesn't compare the code that
     isn't Python's, such as the screens, nor pictures and texts: for those the job `build` is taken at its word.

   Then **Review deployments**, tick `release`, **Approve and deploy**.
6. A few minutes later the draft is under **Releases**. While the run is on, anyone with a GitHub account could get the built files from
   its page; at its end they're only in the draft. If a run fails, the signed ones go after a day and the unsigned ones after 30.
7. Look at the draft:
   - It has two `.apk` files, one `.aab` and `SHA256SUMS`.
   - Download the `arm64-v8a` one, install it on a phone over the version before, and see that the records are still there.
   - Write what's new, at the top of the notes, in place of the words in brackets.
8. **Publish release**, when you're content. Or delete the draft, and nobody has seen it.
9. Once people have it, put its commit (all 40 characters) in `scripts/last_build.txt` and raise the number after `+` in `pubspec.yaml`,
   both in one pull request. **Check** then has each later version go over this one (`scripts/test_android_update.sh`).
   - **When the new version keeps its records another way** (the engine's schema number is higher): no update so far has tried that. The
     check counts rows, so it may stop although nothing is lost: look at each difference. And the older app then has to refuse the new
     one's backup, so that step of the script has to change.
   - **Only one version back is tried.** Some people skip versions, so once a second one is out, try the update from the one before it too.
   - **The older version is built again with the Flutter of today.** After a new Flutter it isn't quite the app people have, and it may
     not build at all. If only that stops the check, it says nothing against the new version.

## When it stops

The run's page says why, in a sentence that says what to do. All it checks before building it says at once.

- If the reason was outside the commit (checks still running, the environment or its secrets), mend it and choose **Re-run failed jobs**.
- If the sentence says that the files couldn't be fetched, choose **Re-run all jobs**: they have to be built again.
- If it says that **a file isn't the one it was**, or its sum (SHA-256, checksum, hash) doesn't fit, and you didn't mean to change that part:
  stop. **Never put the sum from the message in place of the one that's written down**: that would let in whatever came. Try again later, and
  from another network. If it stays so, find out why: look whether the makers say that they changed the file, or ask them.
- If it's in the commit (a version, the engine, the policy, the key's fingerprint), first end the old run if it's still waiting for your
  yes: open it and **Cancel workflow**. The new one would wait behind it. Then delete the tag, merge what mends it, wait for its green
  tick and tag again:

  ```
  git push --delete origin v1.2.3
  git tag -d v1.2.3
  ```

Do that only while the version isn't published. Once people have it, the next one gets a new number.

## If the key is lost, or stolen

**Lost**, both copies or the password: nobody can bring it back. The app on people's phones keeps working, but can never be updated.
You'd make a new key, and everyone would have to make a backup, remove the app, install the one with the new key and bring the backup
back. The release's notes say how, under "If Android refuses the update"; whoever removes the app without a backup loses their records.
While GitHub still has the key, releases go on working, but it can't be got out of there in a simple way: so replace a lost copy
from the other one the same day.

**Stolen**, or perhaps seen by someone: they could make an app that phones take as an update of this one, if they get people to install
it. **Keep the old key** and both copies: the way out needs it. And sign nothing in a hurry.

1. Delete both secrets from the environment, so that nothing more is signed. Say on the releases' page that apps from elsewhere aren't
   to be trusted.
2. Find out how it got out, and close that first. Otherwise the new key goes the same way.
3. **Try to replace the key.** Since Android 9, the oldest this app is for, an update can bring a new key that the old one vouches for.
   People then update as always and keep their records. Make a new key as above, in another file, and let the old one vouch for it:

   ```
   apksigner rotate --out lineage --old-signer --ks sanguity-release.p12 --ks-key-alias sanguity --new-signer --ks sanguity-new.p12 --ks-key-alias sanguity
   ```

   Every version after that is signed with both keys and that `lineage` file, which has to be kept as long as the new key:

   ```
   apksigner sign --ks sanguity-release.p12 --ks-key-alias sanguity --next-signer --ks sanguity-new.p12 --ks-key-alias sanguity --lineage lineage --rotation-min-sdk-version 28 --out signed.apk unsigned.apk
   ```

   The workflow can't do this yet: `scripts/sign_release.sh` knows one key only and would have to be changed first, with
   `android/release-key.txt`. **What isn't proven:** nobody has tried such an update of this app on a phone, and Android's own guide advises
   against replaced keys for Android 12 and older. So try it, on a phone with Android 12 or older and on a newer one, with records in the
   app, before anyone gets it. A phone that hasn't taken the update yet would still take one from the thief.
4. **Only if that doesn't work**, everyone has to change over by hand. **First of all they save a backup**, outside the app, and check
   that it's there: removing the app deletes the records. Then they remove the app, install the one with the new key and bring the backup
   back. The release's notes have these steps too.

## Building it yourself to compare

The steps in the [README](../README.md#building-it) with a tag checked out make the same app, but not the same file. Two builds of one
commit on two of GitHub's machines (December 2026) had the same files inside, in the same order, and all were the same to the last
byte: Flutter's part, the native libraries, Android's part. Except for compiled Python (`.pyc`), loose and in three `.zip` files:

- each has the time its source was written on the building machine, in bytes 9 to 12;
- many, the app's own and the engine's among them, also have the name of the temporary folder they were compiled in, such as
  `/tmp/serious_python_tempMQYQKI/`;
- and the `.zip` files have those times for their files.

The signature is different too, of course: it's kept beside the app's files, not among them, so the files in a release's `.apk` are
the ones that were built. For the bundle it's three files in `META-INF/`. Whether a build on another kind of machine is as close hasn't
been tried.

## Taking a newer version of a part

What's fetched while the app is built has its SHA-256 written down here, and a file with another one stops the build. So a newer version
means a new sum too. Take it from where the makers publish it, not from the file you just downloaded or from the message that stopped the
build, and put nothing in that you didn't mean to change.

**A Python package**, in `python/requirements.txt`: the new version, and the sums of its `.whl` files.

- From PyPI: the package's page, **Download files**, **view details** beside the file that ends in `none-any.whl`.
- The four with six sums for phones come from Flet's index: `https://pypi.flet.dev/<package>/` has a link for each file. The page
  doesn't show the sum: copy the link's address, which has it after `#sha256=`. Take the ones with `cp314-cp314`, of the highest number
  after the version, in the order the head of the file says. After them, from PyPI, the files for Macs and Linux.
- If the new version needs a package that isn't in the list, pip stops and names it: add it in the same way.

**serious_python, and with it Python, SQLite and OpenSSL:** the new version in `pubspec.yaml`, then `flutter pub get`. In Flutter's
cache of packages it says which releases it wants. `scripts/fetch_python.sh` has five values for them, and a sum for each file, which GitHub
shows beside it on the release's page:

- `packager`: serious_python's own version.
- `version`, `made`, `bridge`: Python's full version, `python_build_release_date` and `dart_bridge_version` in
  `android/python_versions.properties` of `serious_python_android`.
- `desktop`: `standaloneReleaseDate` of that Python in `lib/src/python_versions.dart` of `serious_python`.

If Python itself goes from 3.14 to another, change that too in `scripts/env.sh`, `scripts/check_source.sh` (there `cp314` as well),
`scripts/licences.py` (`python3.14`) and the files' names in `scripts/fetch_python.sh`, and take the packages' files for it (`cp314`).

**Flutter:** its version is in both workflows (`FLUTTER_VERSION`, and its commit in `FLUTTER_COMMIT`), in `pubspec.yaml` and in the README. Then
go on as for Gradle.

**Something Gradle fetches**, or a newer Flutter or Flutter plugin that brings some: change the version, get the app ready to build as the
[README](../README.md#building-it) says, and run `bash scripts/write_gradle_sums.sh`. Then read the change in
`android/gradle/verification-metadata.xml`: it may only have what you meant. These sums are of the files your computer just got, as Gradle
writes them down itself: GitHub's checks then fetch the same files from another network, and stop if they differ. Take out what no
version uses any more. The file of `aapt2`,
Android's own tool, is one for Linux and another for Macs (`osx.jar`): Gradle only writes down your computer's, so add the other's sum by hand.
**Gradle itself** is in `android/gradle/wrapper/gradle-wrapper.properties`, with the sum from [gradle.org](https://gradle.org/release-checksums/).

Last, package and build it all, and run `bash scripts/check_source.sh <apk>`.

## What is taken on trust

- **The sums themselves.** They say that a file is still the one it was when its sum was written down, not that it was good then. Those
  who build Python and its packages for phones (Flet) are trusted for that.
- **Google's and Apple's tools:** the Android SDK with its NDK and CMake, and Xcode. Google's own program installs the first, and looks at its
  own sums.
- **What Flutter's own program fetches:** by its version, which is fixed here (`FLUTTER_COMMIT`), but without a sum of ours. That's the Dart
  compiler and the engine's parts that build the app, the engine in the iPhone's app (Android's comes through Gradle, by its sum), the
  icon font in the app, Gradle's starter (`gradlew`, which looks at Gradle's own sum), and the packages from pub.dev that the program
  itself is made of.
- **The machines GitHub lends**, with what's on them: Java, Python, git, curl.

## Google Play

The `.aab` in the draft is what Google Play takes; you may leave it out when you publish. One thing to decide before the first upload:

- Google signs what it hands out. An app from Google Play and one from here can replace each other only if both have the same key, and
  so only if you give Google this one ("use your own key" in Play's app signing). Otherwise people have to stay with one of the two, or
  change over with a backup.

All files of a release have the same version code, the number after the `+`, so with the same key a phone can go from here to Google Play
and back. A store that wants the `.apk` files, with another code for each kind of phone, wouldn't take them. Google Play doesn't need that.

## iPhone

There's no release for the iPhone yet, and no workflow for one. What's missing: an Apple developer account (a yearly fee, and terms to
accept), the app's entry in App Store Connect, and signing by Apple's rules, with a certificate and a profile from that account, done by
Xcode on a Mac. People can get an iPhone app only through Apple: TestFlight for testers, the App Store for everyone. GitHub builds the
app for a simulated iPhone at every change, which needs none of this.

Make the iPhone archive only with `scripts/archive_iphone.sh`; one made in Xcode or with `flutter build ipa` lacks what Apple asks for.
