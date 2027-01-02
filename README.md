# Sanguity for Android and iPhone

A self-contained health records app: everything stays on the phone, no server needed. It's at its very start: it opens,
asks whose records it will hold or brings a backup back, keeps that, takes in files with records, and makes a backup. The
self-hosted app it grows from is [sanguity/sanguity](https://github.com/sanguity/sanguity).

## How it's made

The screens are [Flutter](https://flutter.dev) (`lib/`). Behind them Sanguity's own engine, written in Python, runs
inside the app (`python/`), through [serious_python](https://pub.dev/packages/serious_python). The screens reach it
through a small host (`python/phone_host/`) inside the app's own process: no port is opened. The engine isn't kept
here: it comes from [sanguity/sanguity](https://github.com/sanguity/sanguity), at the commit in `engine.txt`. The key to
the records is in the phone's own secure storage, and the app hands it to the engine at each opening. It hands over the phone's
time zone too, for the engine's days: as Python starts, and, if it has changed, whenever the app comes back to the front.

`lib/opening.dart` decides at each opening what a person sees: a welcome where there are no records, the records, or that
their key isn't there. It alone makes a key, keeps one, or has a backup brought back, and says at its top by which rules.

"Look around first", on that welcome, shows the app full: `lib/example.dart` has made-up records, of one person called Example, that
the engine takes in as it does any file. A band over every page says that they're made up, and has the one tap that removes them
(`lib/screens/made_up.dart`). As long as they're there nothing of a person's own is added, nothing is saved from the app,
nobody is reminded, and the units, which are the phone's, stay as they are.

`lib/backup.dart` makes a backup: one file, saved where the person wants it, that opens on its own, or only with a password
if they add one. What a file lacks is said before it's saved. It says at its top when a backup counts as saved, and how long
the password is on the screen's side.

`lib/adding.dart` holds the files a person picks, or sends from another app, until a screen takes them: with the lock open,
and once. Another app may say anything of what it sends, so on both phones only the bytes are copied, up to a limit.
`testdata/kinds.json` has the kinds of files other apps can send: those the engine reads, which a test compares.

`lib/intake.dart` takes them from there into one person's records: read, checked by the person, added. Only an export that
has nothing to answer or to look at goes in without the check. It says at its top by which rules, such as that else only what
was on the screen is added. `lib/imports.dart` asks the engine, whose words the screens (`lib/screens/adding/`) show.

What's typed in (`lib/typing.dart`, `lib/screens/typing/`) is read by the engine as it's typed. It says in words what would be
saved, with its flag, and only that is saved. The last unit and range are said as a hint and never filled in. A form stays
behind the lock; once the app has ended it's gone, and the next opening says so. A medication of their own isn't read back: its
page shows what was saved, and it's changed and removed there. The tests go by `testdata/typing.json`, which
`scripts/make_type_answers.py` makes.

On Android, a person's files are read in a process of its own that Android walls off from the records, the key and the
network, a new one for each job (`android/app/src/main/kotlin/com/sanguity/app/Reader.kt`). The engine's Python asks for it
(`python/phone_host/android_reader.py`), and `python/reader_start.py` is where it starts. Its Python lies loose in the app's
package, put there by the build (`scripts/pack_reader.py`), and it goes by the phone's time zone as well.
Before it looks at a file, the process gives up for good what reading never needs: making a connection, starting another
process or program, and getting into another process (`android/app/src/main/cpp/seal.c`). If it can't start, or can't give that
up, nothing is read. An iPhone allows no other process, so there it's a thread of the engine's
(`python/phone_host/reading.py`).

A paper is scanned with the camera (`lib/scanning.dart`, `lib/screens/scan_screen.dart`, `lib/screens/pages_screen.dart`). On
Android the app has its own page for it, with a frame that the photo is cut to; an iPhone has one that finds the edges itself
(`ios/Runner/PageCamera.swift`). The pages are kept in the app's own folder, never in the phone's gallery, and go once they're
saved or thrown away, or as the app starts again. The app opens only the photos it has just taken itself. Saved, they're one
document, whose words the engine reads for the search while the app is on the screen; it takes no value out of them. The tests go
by `testdata/scans.json`, which `scripts/make_scan_answers.py` makes.

The words in a photo or a scan are read on the phone, and its pages drawn there, by `python/phone_host/eyes.py`. On Android that's
Android's own decoders and [Tesseract](https://github.com/tesseract-ocr/tesseract), all of it in the walled-off process
(`Pictures.kt`, `cpp/words.c`); `scripts/build_tesseract.sh` builds Tesseract from its release, and gets the English data it reads
by. On an iPhone it's the iPhone's own (`ios/Runner/Eyes.swift`).

`lib/look.dart` has the look: every colour, size of text and corner. `lib/screens/question.dart` has every question, with "Cancel"
first; one whose yes loses something takes no tap in its first second. `lib/screens/whole.dart` keeps a value and its unit on one line. `lib/screens/frame.dart` is what's around the records:
whose they are, the two places at the foot, Today and Records, and "+" between them. Behind the initial at the top (`lib/screens/person_sheet.dart`)
are the other people and what's the app's own. `lib/screens/over.dart` opens every sheet, dialog, calendar and clock, and without
movement where the phone asks for less of it. `uv run scripts/make_look.py` makes the icons, the launcher's too, from `assets/icons/`.

`lib/reminders.dart` has the phone remind of a dose that's due, or of a backup, by itself and with the app closed. The engine
says which and when; the phone's side is `PhoneReminders`, in Kotlin and in Swift. A reminder says whose dose it is and never
which. Android usually brings one within ten minutes of its time, and later while the phone lies still or saves battery: from
Android 12 on, exact alarms would need a permission of their own. One more than 12 hours late isn't shown any more.
After a flight, reminders keep coming at the times of the time zone before, until the app is opened in the new one: only the
engine knows which time a dose taken on the way counts for. On Android a quiet notice says to open the app. An iPhone doesn't wake
a closed app for another time zone, so nothing says it there.

`lib/meds.dart` asks the engine for what Medicines shows (`lib/screens/meds/`): the app works out nothing about the
records itself, and every sentence is the engine's. `lib/doses.dart` logs a dose, and says at its top how a tap is one dose.
One that came from a file is marked as stopped, or as started again, on its page (`lib/screens/typing/taking_screen.dart`).

Labs (`lib/labs.dart`, `lib/screens/labs/`) shows what the engine says of a person's results: values, flags, ranges, sentences
and what a chart has are all the engine's, and no screen works one out. The tests go by the engine's own recorded answers in
`testdata/labs.json`, which `scripts/make_lab_answers.py` makes.

Today (`lib/overview.dart`, `lib/screens/today_screen.dart`) is what a person sees first, and the engine's as well:
what's on it and in which words. The app itself adds the greeting, by the phone's clock, and in the medicine card
(`lib/screens/meds/today_card.dart`) how many of the day's doses are logged and which one's time has gone by. A dose ticked there
is the same as one ticked under Medicines, as both share one `lib/doses.dart` (`lib/screens/doses_around.dart`).

Records (`lib/screens/records_screen.dart`) has the search, the latest records, and the ways to Labs, Medicines, Visits, which is
the Timeline with its visits, Papers, and the allergies and conditions. Each is a page with a way back.

Papers (`lib/documents.dart`, `lib/screens/documents/`) are a person's documents. The app never opens a person's file: the engine
has each page drawn elsewhere, and what comes is looked at before it's decoded (`lib/page_picture.dart`). Only the pages near
the screen are kept, and none at the lock. `lib/document_copy.dart` saves a copy of a file, and says at its top when the app's
own goes. The tests go by `testdata/documents.json`, which `scripts/make_document_answers.py` makes.

`lib/hospitals.dart` finds a hospital by its name or town in a list the app brings along, `assets/hospitals.Z`, so nobody is
asked. It has each one's server too. `scripts/make_hospitals.py` makes it from
[Epic's public list](https://open.epic.com/Endpoints/Brands), anew for each release; its first lines say how. `scripts/hospitals.txt`
has the same for reading, so a change of it can be looked through.

`lib/hospital/` connects to one of them: `connection.dart` signs a person in on the hospital's own page and fetches their records,
again later too, and says at its top by which rules; `fetching.dart` makes files of them, which the engine takes as it does any
others. `sender.dart` is the only part of the app that sends anything, and `test/sends_test.dart` fails for any other, in Dart, Kotlin,
Swift or C; Python is kept from it as it runs (`python/main.py`). `their_hospitals.dart`
knows whose each connection is and gives the engine what came. `lib/screens/hospital/` has the pages, and `hospital_ways.dart`
there the way from one to the next. A build has it only with the app's number at Epic (`--dart-define=EPIC_CLIENT_ID=...`, which isn't kept here), and
knows Epic's practice server only with `--dart-define=EPIC_PRACTICE=true`. The tests have a server of their own on this computer,
for which they make a certificate with `openssl`; the made-up patient's answers in `testdata/hospital.json` are from Epic's
practice server, cut down.

`lib/hospital/phone_side.dart` has what a connection to a hospital needs of the phone: a key that signs for it, made by the phone's
own store of keys, which never gives it out; a place in that phone's secure storage; and the hospital's page for signing in,
in the phone's browser over the app and never inside it. The other side is `HospitalKeys.kt`, `SigningIn.kt` and `ConnectedActivity.kt`,
and `PhoneHospital.swift`. On an iPhone the page leads back to `com.sanguity.app://connected`, which only that page can hand over.
On Android it leads back to `https://sanguity.com/app/connected`, which Android gives to the app and to no other once it has seen that
`https://sanguity.com/.well-known/assetlinks.json` names the key the app is signed with. To a build
signed with another key Android doesn't hand it by itself: the address, with its code, then opens on sanguity.com, where it's worth
nothing without what only the app has. Any app can still send the app such an address by its name, so it's taken only while such a page is open. An iPhone keeps the keys when the app is removed, so the app deletes them at its first
start.

`lib/more.dart` and `lib/screens/more/` have a person's profile, the changes they made with their Undo, what else is saved of them
that has no page of its own, their allergies and conditions first, and an export of everything, which `lib/export.dart` has the
engine make, hands to the phone's save sheet, and has deleted whatever came of it.
What a field of the profile is, how it's chosen and why it's refused is the engine's; the app knows the kinds of fields only,
and leaves out one it doesn't know. Removing somebody can't be undone, so it has a page of its own and asks for their name.

Records that turn out to be damaged are said to be so by one part on every page (`Damaged` in `lib/screens/page.dart`), with
the ways to save what can be read and to bring back a backup. Only from there, and where the records don't open for damage,
does a backup take the place of what's on the phone (`lib/screens/replace_page.dart`): after a page that says what it means,
the phone's lock, and a last question that says whose the backup is and when it was saved. A backup brought back any other way
leaves records that are there as they are.

It opens with the phone's own lock, and locks again after it was away for a while (`lib/lock/`).

So three things guard the records:

- **The lock** is the phone's: a finger, a face or its passcode. It keeps out whoever holds the unlocked phone. On a phone
  without a screen lock the app opens for anyone, and says so.
- **The key** encrypts the records. The app makes it, nobody sees it, and it never leaves the phone but inside a backup.
  Android deletes it with the app. An iPhone keeps it when the app is removed, though not the records.
- **A backup** is one file with the records and their key. On its own it's all that's needed to bring them back, on Android
  or an iPhone, so whoever has the file can read them: it belongs where only its owner can get to it. With a password, which
  is off by default, it opens only with that. The app keeps the password. It asks for the phone's lock before it shows it,
  and before one is added, changed or turned off; nobody can reset it. Without the file nothing brings the records back
  from a lost phone.

Android 9 and up, iOS 15 and up. The Android app people install asks for the internet, which only the connections to hospitals use (`lib/hospital/`), the two for the phone's
lock, one to show reminders, which Android 13 and up asks about once the first is turned on, one to hear of a restart and
set them again, and one for the camera, which Android asks about the first time a page is scanned. What the camera's package
wants beyond that, the microphone among it, is taken out again. An iPhone scans on a page of Apple's own: Flutter's `camera`
isn't used, as it brings its iPhone side, which can record sound; `scripts/check_iphone.py` fails if that comes in. The app
keeps its data out of Android's backups and its transfers to a new phone; `scripts/check_apk.sh <apk>` checks all of that,
that other apps can only open the app, send it files and lead back from a hospital's page, that the reader of files is walled off, and that the licence of
every part is in the app. It also looks at what's inside (`scripts/check_inside.py`): every library loads on a
phone with memory pages of 16 KB, our own parts have no address of another machine but the few that are named there, which open
in the phone's browser or are only said, and the hospitals' servers, all https, in a file of their own, there's no test and
no record, and the file has no more megabytes than `scripts/app_sizes.txt` allows. GitHub writes each file's size in the run's summary.

About Sanguity, behind the initial, has the versions, the license, the licenses of the parts, and the way to report a problem: the
phone's browser opens one page, which only the phone's own code names, and the app sends nothing. With an engine that has
no release's tag the app says "Test build" there. It shows the privacy policy too, once there's an
`assets/privacy-policy.md`; `scripts/check_privacy_policy.sh` fails without one, for a release.

Apple asks each app for a list of what it collects, and why it uses a few things that could tell phones apart, such as the
age of a file or the free space. Nothing is collected; the reasons are in `ios/Runner/PrivacyInfo.xcprivacy`, and in
`ios/PrivacyManifests/` for the parts that come without. `scripts/check_iphone.py` looks for such uses in the built app and
fails for one without a reason. Don't make an archive with Product > Archive in Xcode or a plain `flutter build ipa`: it would lack
the reasons in `ios/PrivacyManifests/`, so the build stops. `scripts/archive_iphone.sh` puts them in.

## Building it

You need Flutter 3.50.3, and the Android SDK with its NDK and CMake or, for the iPhone, a Mac with Xcode. From this folder:

```bash
bash scripts/fetch_engine.sh             # the engine, into python/engine/
bash scripts/package_python.sh Android   # or iOS
bash scripts/build_tesseract.sh Android  # not for the iPhone; once, and when the script changes
source scripts/env.sh                    # after packaging, in the shell that builds
flutter build apk --release --split-per-abi --target-platform android-arm64,android-x64
flutter build ios --simulator --debug    # on a Mac, after packaging for iOS
bash scripts/archive_iphone.sh           # the same, for a real iPhone: an archive to sign, looked at
```

### The licences of the parts

Packaging Python also gathers the licence of everything it puts in the app, each package's from the package itself, in
`assets/licences.json` (`scripts/licences.py`). It stops, and names the part, if one has no licence or one that isn't known to
go with an app store's rules: the exception below is only for Sanguity's own work.

- A new Python package mostly needs nothing. If it has Rust in it, `python3 scripts/licences.py --rust` gets the texts of that.
- A package with a compiled library needs a list of what's in it from its makers (an SBOM), or a line in `IN_C` there.
- What others wrote in a package is sometimes only told in the comments of its sources, which the app's compiled files don't
  have. So packaging looks at the sources first, Python's own library among them, and stops at a line about a copyright or a
  licence that isn't in the list: its text goes in `scripts/licences/inside/` (of Python's library, at the end of
  `python-parts.txt`), or the line in `JUDGED` if it adds nothing. Without that look there's no list, and no app.
- Something built in another way, such as a library in C, a font, or one that Gradle fetches, is one line in `PARTS`, and its
  text in `scripts/licences/`.
- `python3 scripts/licences.py --check <app>` compares a finished app with its list.

It doesn't see:

- what a package's makers left out of their SBOM, or what's in a compiled library whose line in `PARTS` or `IN_C` is there but
  no longer tells all: when `cryptography`, `cffi` or `argon2-cffi-bindings` changes its version, look at what it's built from;
- a notice that stands only in the sources of a compiled library, or in a comment of a Dart package. The first part of
  `python-parts.txt` is from Python's own documentation: look at that when Python changes its version;
- a `.jar` or `.aar` that a Flutter plugin brings in its own folder, not by Gradle, and code that Xcode builds into the app or
  a plugin without a framework of its own;
- that a text in `scripts/licences/` is still the one of the release in the app.

## Tests

```bash
flutter analyze
flutter test
bash scripts/test_kotlin.sh              # needs kotlinc and java
bash scripts/fetch_engine.sh             # once, and when engine.txt changes
# Files to add, made up, and what your computer makes of each, into build/samples/: for the tests here and on the phones
uv run --no-project --python 3.14 --with-requirements python/requirements.txt python scripts/samples.py
bash scripts/build_tesseract.sh host     # if you like: Tesseract for this computer, for a few more of the tests below
uv run --no-project --python 3.14 --with-requirements python/requirements.txt --with pyyaml==6.0.5 python -m unittest discover -s python/tests
```

`android/gradlew -p android :app:testDebugUnitTest` runs the Kotlin tests of the reminders and of a photo's cut, once the Android app was built.

The widget tests of Today, Records, the Timeline, Medicines, adding files, typing in, scanning, what's behind the initial and backups go by what the engine
itself answered (`testdata/overview.json`, `testdata/timeline.json`, `testdata/medications.json`, `testdata/adding.json`,
`testdata/typing.json`, `testdata/scans.json`, `testdata/more.json`, `testdata/backup.json`). When `engine.txt` changes, `scripts/make_overview_answers.py`,
`scripts/make_timeline_answers.py`, `scripts/make_med_answers.py`, `scripts/make_add_answers.py`, `scripts/make_type_answers.py`,
`scripts/make_scan_answers.py`, `scripts/make_more_answers.py` and `scripts/make_backup_answers.py` ask it anew; their first lines say how.

To see the screens without a phone: `PICTURES=<folder> flutter test test/pictures.dart` puts a picture of each in the folder.

Every pull request also builds both apps on GitHub and runs them on a simulated Android phone and a simulated iPhone
(`.github/workflows/check.yml`). With an emulator of your own, after the steps under "Building it":

```bash
# Not on your own phone: they remove the app and its records
bash scripts/test_android.sh build/app/outputs/flutter-apk/app-x86_64-release.apk
bash scripts/test_android_backup.sh build/app/outputs/flutter-apk/app-x86_64-release.apk   # sets a PIN, moves the clock
bash scripts/test_android_reminders.sh build/app/outputs/flutter-apk/app-x86_64-release.apk   # the same, and restarts it
bash scripts/test_android_reader.sh build/app/outputs/flutter-apk/app-x86_64-release.apk   # or an app bundle
bash scripts/test_android_pages.sh build/app/outputs/flutter-apk/app-x86_64-release.apk    # an emulator with 16 KB pages
bash scripts/build_last.sh build/last.apk
bash scripts/test_android_update.sh build/last.apk build/app/outputs/flutter-apk/app-x86_64-release.apk   # from the last version to this one
bash scripts/test_android_moments.sh                                                       # fills the phone, too
bash scripts/test_iphone.sh                                                                # on a Mac; with app, screens or moments only that part
```

`test_android_backup.sh` uses the release app as a person does, by what the screen says and by taps: the lock with a PIN, a
backup through Android's own file sheets, everything wiped and brought back, an export, and the app ended at bad moments. That a backup
file cut short is refused as damaged isn't tried on a phone, only in the engine's own tests. `test_android.sh` also sends
the app files from another one (`scripts/sender/`). Both need an emulator without Google Play. For another Android, 9 for
example:
`gh workflow run check.yml --ref <branch> -f api-level=28`. With `-f only='the one with 16 KB pages'` only that phone runs.

Both phones add the engine's own made-up samples and ten years of made-up records (`integration_test/add_test.dart`): each
review has to be the one a computer gave in the same run. What it took is in the run's summary.

On both phones the app is also ended at bad moments, as a phone ends one, and the phone filled (`integration_test/moments.dart`,
`scripts/moments.sh`): while files are unpacked and read, at the review, while they're saved and undone, while a page is scanned
and its words are read. Each time the records have to be whole or as before, with nothing plain left on the phone.
The iPhone's alone: `gh workflow run check.yml --ref <branch> -f only='the app ended at bad moments on an iPhone'`.

`integration_test/together_test.dart` has one person's records come in all three ways, typed, scanned and as a whole export,
closes the app, searches for something of each and undoes the export: the other two have to stay.

How long a phone takes over far bigger files than those, and how much memory, is measured by hand, on Android:
`gh workflow run check.yml --ref <branch> -f api-level=35 -f only='how long the biggest files take'`. The files are made there
(`scripts/big_samples.py`), up to an Apple Health export of 1000 MB.

`test_android_reader.sh` tries the wall around the reader, from inside it, in the release app: its check is a package of its
own that Android runs inside the app (`scripts/reader_check/`), and the jobs it asks for are put only in the copy it
installs. What the process gives up is tried before and after, and the run's summary says what Android's own code asked for of it.
As the simulated phones aren't arm64, `python/tests/test_seal.py` tries the same on an arm64 computer of GitHub's, and reads the
samples there; by hand with `-f only="the reader's filter on arm64"`.
GitHub runs it on the app bundle too, installed in several packages as Google Play does. It has the reader read the
made-up papers in `testdata/papers/` too, and files made to break it (`scripts/reader_check/papers.py`), with no more memory than
the engine leaves it; on the iPhone `integration_test/phone_test.dart` does. All three scripts run on another Android with the
line above.

`test_android_pages.sh` opens the release app on a phone with memory pages of 16 KB (the emulator's images `google_apis_ps16k`),
has another app send it the MyChart sample, adds it and saves a backup. GitHub runs it on `main`, and with the line above.

`test_android_reminders.sh` waits for a real reminder with the app closed, looks at the locked phone, taps the reminder, also
with Android's save sheet open, takes the phone to another time zone, with the app behind and closed, puts the clock back, and
restarts the phone and updates the app without opening it. On the iPhone only the phone's own side is tried, in
`phone_test.dart`: that a reminder comes at its moment, or in another time zone where that's over, and that it's taken away.
Tapping one there, and the question for leave, are for people.

`test_android_update.sh` gives the last version people had (`scripts/last_build.txt`) records, a schedule, a password and a backup,
puts this version over it and looks for all of it; then the older one over this one, which Android refuses, a month in which
nobody opens the app, and backups of a later version in the older app. GitHub runs only that with
`-f only='from one version to the next'`.

On the iPhone nothing can tap the system's own screens, so two parts of the app are replaced there, in the tests' code only:
the file sheets by a copy to and from the app's folder, and the lock's prompt by a yes. (`timeline_test.dart`,
`medications_test.dart`, `adding_test.dart`, `type_in_test.dart` and `together_test.dart` do the same on both phones.) The lock
itself is in the pictures the script takes of the app as it is (`iphone-app-run`): it asks for the passcode, stays locked after
another app, and opens for a simulated face. Nothing checks those pictures: look at them.

The pictures for the stores are made from the app as it is, with made-up records, on both simulated phones:
`gh workflow run store-pictures.yml --ref <branch>` (`-f phone=android` or `iphone` for one of them), then the run's `store-pictures`. Look at each before a store gets it.
`scripts/store_pictures.sh` takes them and `scripts/store_records.py` has the records.

## Releasing it

A tag has GitHub build, check and sign the Android app, and leave it as a draft: [docs/releasing.md](docs/releasing.md).

## License

[GNU Affero General Public License v3.0](LICENSE), with an [exception](LICENSE-EXCEPTION.md) that lets it be published
in app stores.
