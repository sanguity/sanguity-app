# Sanguity for Android and iPhone

A self-contained health records app: everything stays on the phone, no server needed. It's at its very start: it opens,
asks whose records it will hold or brings a backup back, keeps that, and makes a backup. The self-hosted app it grows
from is [sanguity/sanguity](https://github.com/sanguity/sanguity).

## How it's made

The screens are [Flutter](https://flutter.dev) (`lib/`). Behind them Sanguity's own engine, written in Python, runs
inside the app (`python/`), through [serious_python](https://pub.dev/packages/serious_python). The screens reach it
through a small host (`python/phone_host/`) inside the app's own process: no port is opened. The engine isn't kept
here: it comes from [sanguity/sanguity](https://github.com/sanguity/sanguity), at the commit in `engine.txt`. The key to
the records is in the phone's own secure storage, and the app hands it to the engine at each opening.

`lib/opening.dart` decides at each opening what a person sees: a welcome where there are no records, the records, or that
their key isn't there. It alone makes a key, keeps one, or has a backup brought back, and says at its top by which rules.

`lib/backup.dart` makes a backup: one encrypted file, saved where the person wants it, that only their ten recovery words
open. It says at its top when a backup counts as saved, and where the words are kept meanwhile.

It opens with the phone's own lock, and locks again after it was away for a while (`lib/lock/`).

Android 9 and up, iOS 15 and up. The Android app people install has no internet permission, only the two for the phone's
lock, and keeps its data out of Android's backups and its transfers to a new phone; `scripts/check_apk.sh <apk>` checks
all of that.

## Building it

You need Flutter 3.50.3, and the Android SDK or, for the iPhone, a Mac with Xcode. From this folder:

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
bash scripts/fetch_engine.sh             # once, and when engine.txt changes
uv run --no-project --python 3.14 --with-requirements python/requirements.txt python -m unittest discover -s python/tests
```

Every pull request also builds both apps on GitHub and opens them on a simulated Android phone and a simulated iPhone
(`.github/workflows/check.yml`). With an emulator of your own, after the steps under "Building it":

```bash
bash scripts/test_android.sh build/app/outputs/flutter-apk/app-x86_64-release.apk   # not on your own phone: it removes the app and its records
bash scripts/test_iphone.sh                                                         # on a Mac
```

## License

[GNU Affero General Public License v3.0](LICENSE), with an [exception](LICENSE-EXCEPTION.md) that lets it be published
in app stores.
