# Sanguity for Android and iPhone

A self-contained health records app: everything stays on the phone, no server needed. It's at its very start: it
builds and opens, and can't do anything yet. The self-hosted app it grows from is
[sanguity/sanguity](https://github.com/sanguity/sanguity).

## How it's made

The screens are [Flutter](https://flutter.dev) (`lib/`). Behind them Sanguity's own engine, written in Python, will run
inside the app (`python/`), through [serious_python](https://pub.dev/packages/serious_python). The screens will reach it
through a small host (`python/phone_host/`) inside the app's own process: no port is opened. The engine isn't kept
here: it comes from [sanguity/sanguity](https://github.com/sanguity/sanguity), at the commit in `engine.txt`.

Android 9 and up, iOS 15 and up. The Android app people install has no internet permission, and keeps its data out of
Android's backups and its transfers to a new phone; `scripts/check_apk.sh <apk>` checks all three.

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

Every pull request also builds both apps on GitHub (`.github/workflows/check.yml`).

## License

[GNU Affero General Public License v3.0](LICENSE), with an [exception](LICENSE-EXCEPTION.md) that lets it be published
in app stores.
