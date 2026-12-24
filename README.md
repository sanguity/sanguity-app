# Sanguity for Android and iPhone

A self-contained health records app: everything stays on the phone, no server needed. It's at its very start: it opens,
asks whose records it will hold or brings a backup back, keeps that, takes in files with records, and makes a backup. The self-hosted app it grows
from is [sanguity/sanguity](https://github.com/sanguity/sanguity).

## How it's made

The screens are [Flutter](https://flutter.dev) (`lib/`). Behind them Sanguity's own engine, written in Python, runs
inside the app (`python/`), through [serious_python](https://pub.dev/packages/serious_python). The screens reach it
through a small host (`python/phone_host/`) inside the app's own process: no port is opened. The engine isn't kept
here: it comes from [sanguity/sanguity](https://github.com/sanguity/sanguity), at the commit in `engine.txt`. The key to
the records is in the phone's own secure storage, and the app hands it to the engine at each opening. It hands over the phone's
time zone too, for the engine's days: as Python starts, and, if it has changed, whenever the app comes back to the front.

`lib/opening.dart` decides at each opening what a person sees: a welcome where there are no records, the records, or that
their key isn't there. It alone makes a key, keeps one, or has a backup brought back, and says at its top by which rules.

`lib/backup.dart` makes a backup: one file, saved where the person wants it, that opens on its own, or only with a password
if they add one. It says at its top when a backup counts as saved, and how long the password is on the screen's side.

On Android, a person's files are to be read in a process of its own that Android walls off from the records, the key and the
network, a new one for each job (`android/app/src/main/kotlin/com/sanguity/app/Reader.kt`). The engine's Python asks for it
(`python/phone_host/android_reader.py`), and `python/reader_start.py` is where it starts. Its Python lies loose in the app's
package, put there by the build (`scripts/pack_reader.py`), and it goes by the phone's time zone as well.

`lib/adding.dart` holds the files a person picks, or sends from another app, until a screen takes them: with the lock open,
and once. Another app may say anything of what it sends, so on both phones only the bytes are copied, up to a limit.
`testdata/kinds.json` has the kinds of files other apps can send: those the engine reads, which a test compares.

`lib/intake.dart` takes them from there into one person's records: read, checked by the person, added. It says at its top by
which rules, such as that only what was on the screen is added. `lib/imports.dart` asks the engine, whose words the screens
(`lib/screens/adding/`) show.

`lib/look.dart` has the look: every colour, size of text and corner. `lib/screens/frame.dart` is what's around the records:
whose they are, and the five tabs. `uv run scripts/make_look.py` makes the icons, the launcher's too, from `assets/icons/`.

`lib/meds.dart` asks the engine for what the Medications tab shows (`lib/screens/meds/`): the app works out nothing about the
records itself, and every sentence is the engine's. `lib/doses.dart` logs a dose, and says at its top how a tap is one dose.

It opens with the phone's own lock, and locks again after it was away for a while (`lib/lock/`).

So three things guard the records:

- **The lock** is the phone's: a finger, a face or its passcode. It keeps out whoever holds the unlocked phone. On a phone
  without a screen lock the app opens for anyone, and says so.
- **The key** encrypts the records. The app makes it, nobody sees it, and it never leaves the phone but inside a backup.
  Android deletes it with the app. An iPhone keeps it when the app is removed, though not the records.
- **A backup** is one file with the records and their key. On its own it's all that's needed to bring them back, on Android
  or an iPhone, so whoever has the file can read them: it belongs where only its owner can get to it. With a password, which
  is off by default, it opens only with that. The app keeps the password and shows it after the phone's lock; nobody can
  reset it. Without the file nothing brings the records back from a lost phone.

Android 9 and up, iOS 15 and up. The Android app people install has no internet permission, only the two for the phone's
lock, and keeps its data out of Android's backups and its transfers to a new phone; `scripts/check_apk.sh <apk>` checks
all of that, and that the reader of files is walled off.

## Building it

You need Flutter 3.50.3, and the Android SDK with its NDK and CMake or, for the iPhone, a Mac with Xcode. From this folder:

```bash
bash scripts/fetch_engine.sh             # the engine, into python/engine/
bash scripts/package_python.sh Android   # or iOS
source scripts/env.sh                    # after packaging, in the shell that builds
flutter build apk --release --split-per-abi --target-platform android-arm64,android-x64
flutter build ios --simulator --debug    # on a Mac, after packaging for iOS
```

## Tests

```bash
flutter analyze
flutter test
bash scripts/test_kotlin.sh              # needs kotlinc and java
bash scripts/fetch_engine.sh             # once, and when engine.txt changes
uv run --no-project --python 3.14 --with-requirements python/requirements.txt python -m unittest discover -s python/tests
```

The widget tests of the Timeline, of Medications and of adding files go by what the engine itself answered
(`testdata/timeline.json`, `testdata/medications.json`, `testdata/adding.json`). When `engine.txt` changes,
`scripts/make_timeline_answers.py`, `scripts/make_med_answers.py` and `scripts/make_add_answers.py` ask it anew; their first
lines say how.

To see the screens without a phone: `PICTURES=<folder> flutter test test/pictures.dart` puts a picture of each in the folder.

Every pull request also builds both apps on GitHub and runs them on a simulated Android phone and a simulated iPhone
(`.github/workflows/check.yml`). With an emulator of your own, after the steps under "Building it":

```bash
# Not on your own phone: they remove the app and its records
bash scripts/test_android.sh build/app/outputs/flutter-apk/app-x86_64-release.apk
bash scripts/test_android_backup.sh build/app/outputs/flutter-apk/app-x86_64-release.apk   # sets a PIN, moves the clock
bash scripts/test_android_reader.sh build/app/outputs/flutter-apk/app-x86_64-release.apk   # or an app bundle
bash scripts/test_iphone.sh                                                                # on a Mac
```

`test_android_backup.sh` uses the release app as a person does, by what the screen says and by taps: the lock with a PIN, a
backup through Android's own file sheets, everything wiped and brought back, and the app ended at bad moments. That a backup
file cut short is refused as damaged isn't tried on a phone, only in the engine's own tests. `test_android.sh` also sends
the app files from another one (`scripts/sender/`). Both need an emulator without Google Play. For another Android, 9 for
example:
`gh workflow run check.yml --ref <branch> -f api-level=28`.

`test_android_reader.sh` tries the wall around the reader, from inside it, in the release app: its check is a package of its
own that Android runs inside the app (`scripts/reader_check/`), so the app has no way in for it. GitHub runs it on the app
bundle too, installed in several packages as Google Play does. Both scripts run on another Android with the line above.

On the iPhone nothing can tap the system's own screens, so two parts of the app are replaced there, in the tests' code only:
the file sheets by a copy to and from the app's folder, and the lock's prompt by a yes. (`timeline_test.dart`,
`medications_test.dart` and `adding_test.dart` do the same on both phones.) The lock itself is in the pictures the
script takes of the app as it is (`iphone-run`): it asks for the passcode, stays locked after another app, and opens for a
simulated face. Nothing checks those pictures: look at them.

## License

[GNU Affero General Public License v3.0](LICENSE), with an [exception](LICENSE-EXCEPTION.md) that lets it be published
in app stores.
