# Releasing the Android app

You push a tag. GitHub checks that nothing speaks against the release, builds the app, asks you for a yes, signs it, and leaves a
**draft** that only people who may change this repository see. You look at it, try it, and publish it yourself. Nothing here publishes.

- [Once: the signing key](#once-the-signing-key)
- [Once: the environment on GitHub](#once-the-environment-on-github)
- [Each release](#each-release)
- [When it stops](#when-it-stops)
- [If the key is lost, or stolen](#if-the-key-is-lost-or-stolen)
- [Building it yourself to compare](#building-it-yourself-to-compare)
- [Google Play](#google-play)
- [iPhone](#iphone)

## Once: the signing key

Android lets an app be updated only by whoever has the key its first version was signed with. So there's one key for all versions, it's
made once, and it has to last for as long as the app does. It's a small file with a password. Both stay with you: never in a chat, an
email, or a repository.

### 1. Make it, on your own computer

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

## Once: the environment on GitHub

An environment keeps the key and gives it to a job only after you say yes. Do this before you push a tag.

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
5. Copy something else, so that the key isn't on the clipboard any more, and clear the clipboard's history if your computer keeps one.
   Close the terminal. Delete the file from the computer once both copies have opened.

GitHub never shows a secret again, not even to you: it isn't one of the two copies.

## Each release

1. In `pubspec.yaml` set the version, `version: 1.2.3+4`. The part after `+` is the version code: higher than in any tag before.
   A version for testers ends in `-test`: `version: 1.2.3-test+4`. It may have an engine that isn't released and no privacy policy yet.
   It's signed with the same key, so later versions go over it. The very first one should be such a test.
2. For any other version: `engine.txt` names the commit of a [released Sanguity](https://github.com/sanguity/sanguity/releases), and
   `assets/privacy-policy.md` has the approved privacy policy.
3. Merge that into `main` and wait until its **Check** has a green tick: up to an hour or so.
4. Tag that commit, with a `v` and the version without its `+` part:

   ```
   git fetch origin
   git tag v1.2.3 origin/main
   git push origin v1.2.3
   ```

   If something else was merged since, write the commit's number in place of `origin/main`.
5. On GitHub, under **Actions → Release**, the run first checks and builds, about half an hour, then waits. GitHub sends you a mail.
   Say yes only if this is a tag you pushed: open the run, look at the tag's name, then **Review deployments**, tick `release`,
   **Approve and deploy**.
6. A few minutes later the draft is under **Releases**. While the run is on, anyone with a GitHub account could get the built files from
   its page; at its end they're only in the draft. If a run fails, they go after a day.
7. Look at the draft:
   - It has two `.apk` files, one `.aab` and `SHA256SUMS`.
   - Download the `arm64-v8a` one, install it on a phone over the version before, and see that the records are still there.
   - Write what's new, at the top of the notes, in place of the words in brackets.
8. **Publish release**, when you're content. Or delete the draft, and nobody has seen it.

## When it stops

The run's first page says why, in a sentence that begins with `STOP:` and says what to do. All it checks before building it says at once.

- If the reason was outside the commit (checks still running, the environment not made), mend it and choose **Re-run failed jobs**.
- If it's in the commit (a version, the engine, the policy, the key's fingerprint), delete the tag, merge what mends it, wait for its
  green tick and tag again:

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

**Stolen**, or perhaps seen by someone: they could make an app that phones take as an update of this one. Delete both secrets from the
environment, so that nothing more is signed. Then make a new key and tell people, on the releases' page, to go over to it as above.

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

## Google Play

The `.aab` in the draft is what Google Play takes; you may leave it out when you publish. Two things to decide before the first upload:

- Google signs what it hands out. An app from Google Play and one from here can replace each other only if both have the same key, and
  so only if you give Google this one ("use your own key" in Play's app signing). Otherwise people have to stay with one of the two.
- Flutter adds 2000 (`arm64-v8a`) or 4000 (`x86_64`) to the version code in the `.apk` files, and nothing in the `.aab`. So a phone that
  has the app from here would take the one from Google Play for an older version.

## iPhone

There's no release for the iPhone yet, and no workflow for one. What's missing: an Apple developer account (a yearly fee, and terms to
accept), the app's entry in App Store Connect, and signing by Apple's rules, with a certificate and a profile from that account, done by
Xcode on a Mac. People can get an iPhone app only through Apple: TestFlight for testers, the App Store for everyone. GitHub builds the
app for a simulated iPhone at every change, which needs none of this.
