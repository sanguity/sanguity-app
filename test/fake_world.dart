import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:sanguity_app/engine/engine.dart';
import 'package:sanguity_app/phone/phone.dart';

import 'fake_adding.dart';
import 'fake_backups.dart';
import 'fake_channel.dart';
import 'fake_documents.dart';
import 'fake_labs.dart';
import 'fake_meds.dart' hide answered;
import 'fake_meds.dart' as meds_book show answered;
import 'fake_more.dart';
import 'fake_phone.dart';
import 'fake_records.dart';
import 'fake_scans.dart';
import 'fake_typing.dart';

/// As the engine says whose a backup is and when it was saved ("look" in testdata/backup.json).
String backupSaid(List<String> names) =>
    'This backup has the records of ${[for (final name in names) '“$name”'].join(' and ')}. '
    'It was saved on Fri, Dec 25, 2026, 6:02\u00a0PM.';
const needsSaid = 'This backup has a password.';
const wrongSaid = "That password doesn't open this backup. Capital letters and spaces count.";

/// Records in one folder on the phone, sealed with [key]. A restored backup's are [unopened] until a start finished.
class Kept {
  Kept(this.key, this.names, {this.unopened = false, this.ids});
  String key;
  final List<String> names;

  /// Their numbers; null is 1, 2 and so on.
  List<int>? ids;
  List<int> get numbers => ids ?? [for (var n = 1; n <= names.length; n++) n];
  bool unopened;

  /// No number is given twice.
  void remove(int at) {
    ids = [...numbers]..removeAt(at);
    names.removeAt(at);
  }
}

/// A phone and the engine on it, with what each keeps, as python/phone_host/opening.py and the engine's phone_backup.py
/// treat it. Everything either is asked is a step in [log]. The app can be stopped at any of them ([stopAt]) and opened
/// again ([restart]), and then goes by what was kept until there.
class World extends FakePhone with FakeBackups {
  final log = <String>[];

  /// What the engine says it was made from.
  String madeFrom = 'abc';

  /// The records' folder, a backup brought back that waits to be opened, and what was moved aside for it.
  Kept? data, waiting, replaced;

  /// The app's copy of the file to restore; [fileNames] and [fileKeys] are what's in it, and [filePassword] what opens it,
  /// if it has one. With [foreign] it isn't a backup at all.
  bool incoming = false, foreign = false;
  String? filePassword;
  List<String> fileNames = ['Ben'], fileKeys = [newKey()];

  /// What bringing a backup back is answered with, each time, instead of the truth.
  (int, Object)? noRestore;

  /// Whether each restore was to replace what's here.
  final replaces = <bool>[];

  /// While it's set the engine is at it.
  Completer<void>? restoring;

  /// Why the next opening fails, each once: before anything is moved, or, with a "!", once a restore is in its place.
  final opensFail = <String>[];

  /// The next keepKeys fails; with [keepsAnyway] the keys are in place though it did.
  bool keepFailsOnce = false, keepsAnyway = false;

  /// The key is there or not, but the phone doesn't say: it can't be read, nor another one kept.
  bool unreadable = false;

  /// What reading the key comes to instead of the truth, each once.
  final readsAs = <KeyRead>[];

  /// The answer to the next profile, for a refusal.
  (int, Object)? noProfile;

  /// While it's set, saying who's there takes that long.
  Completer<void>? saying;

  /// The names come as something that isn't a list.
  bool noNames = false;
  bool noNamesOnce = false;

  /// Told once somebody is made.
  void Function()? made;

  /// The time zones the phone and Python have.
  String zone = 'America/New_York', pythonsZone = 'America/New_York';

  /// What the engine says of the reminders, and how often it was asked. (Not in [log], as it's asked beside everything.)
  (int, Object?) reminders = (
    200,
    const {'reminders': <Object>[], 'due': <Object>[], 'notices': <Object>[], 'unsure': <Object>[]},
  );
  int get remindersAsked => remindersZones.length;

  /// The time zone Python had, each time it was asked.
  final remindersZones = <String>[];

  /// More files than the profiles', so the engine says there may be records.
  bool leftovers = false;

  /// The engine's Labs.
  FakeLabs? labs;

  /// The engine's Timeline, records and corrections.
  FakeRecords? records;

  /// The engine's Medications.
  FakeMeds? meds;

  /// The engine's Documents.
  FakeDocuments? documents;

  /// The engine's pages of More.
  FakeMore more = FakeMore();

  /// How often the pages kept were to go.
  int forgets = 0;

  /// The engine's imports.
  FakeAdding? imports;

  /// The engine's part in typing something in.
  FakeTyping? typing;

  /// The engine's scans, and the words it reads.
  final scans = FakeScans();

  /// Whether the engine was to read words, each time it was told.
  final readsWords = <bool>[];

  int channels = 0;
  String? openKey; // while the engine is open, the first key it was opened with
  _WorldChannel? _screen;

  /// The step at which the app is stopped, counted from now; null is never.
  int? stopAt;
  int _life = 0;

  /// What the step is for happens only if the app is still there after it.
  Future<void> step(String what) async {
    final life = _life;
    log.add(what);
    if (stopAt case final left?) stopAt = left - 1;
    if (stopAt == 0) _life++;
    if (life != _life) await Completer<void>().future; // never
  }

  bool get stopped => stopAt == 0;

  /// The app's process is gone, and what's on the phone is as it was then.
  void restart() {
    _life++;
    stopAt = openKey = _screen = null;
  }

  Engine engine() {
    log.add('engine');
    channels++;
    final channel = _screen = _WorldChannel(this);
    scheduleMicrotask(() => channel.tell());
    return Engine(channel, phoneZone: () async => zone);
  }

  /// The engine says again what's there.
  void tellAgain() => _screen!.tell();

  /// The engine says that it failed, whatever it's at.
  void fail() => _screen!.say({'event': 'failed', 'said': failedSaid});

  Map<String, Object?> get loaded => {
    'event': 'loaded',
    'records': leftovers || replaced != null || (data?.names.isNotEmpty ?? false),
    'restored': _restored,
    'open': openKey != null,
    'zone': pythonsZone,
  };

  bool get _restored => waiting != null || (data?.unopened ?? false);

  @override
  Future<KeyRead> readKeys() async {
    await step('read');
    if (readsAs.isNotEmpty) return readsAs.removeAt(0);
    return unreadable ? KeyUnreadable() : keys;
  }

  @override
  Future<void> keepKeys(List<String> keys) async {
    await step('keep ${keys.length}');
    final fails = keepFailsOnce || unreadable;
    keepFailsOnce = false;
    if (!fails || keepsAnyway && !unreadable) this.keys = KeyThere([...keys]);
    await step('kept');
    if (fails) throw PhoneFailed(keepSaid);
  }

  @override
  Future<void> keepOutOfBackups() async {
    await step('keepOut');
    return super.keepOutOfBackups();
  }

  String? pickedTo;
  Completer<void>? picking; // while it's set the picker is up

  @override
  Future<bool> pickFile(String to) async {
    pickedTo = to;
    await picking?.future;
    return incoming = picks;
  }

  Future<(int, Object?)> _answer(
    _WorldChannel screen,
    String method,
    String path,
    Object? asked,
    Map<String, Object?> head,
  ) async {
    final post = method == 'POST';
    if (path == '/host/forget') return (200, {'forgets': ++forgets}); // at any time, beside whatever goes on
    if (FakeScans.has(path) && openKey != null) return scans.answer(head, asked);
    if (path == '/api/phone/reminders') {
      remindersZones.add(pythonsZone);
      return openKey == null ? (500, {'detail': brokeSaid}) : reminders;
    }
    await step('$path${post ? '' : '?'}');
    switch (path) {
      case '/host/open':
        final answer = _open(((asked as Map)['keys'] as List).cast<String>());
        await step('open: ${answer.$1}');
        if (answer.$1 == 200) screen.say({'event': 'ready', 'engine': madeFrom});
        return answer;
      case '/host/restore':
        await restoring?.future;
        final answer =
            noRestore ?? _restore(screen, (asked as Map)['password'] as String?, replace: asked['replace'] as bool);
        await step('restore: ${answer.$1}');
        return answer;
    }
    if (path == '/host/look') {
      await restoring?.future;
      looked++;
      if (noRestore case final no?) return no;
      if (_notRead((asked as Map)['password'] as String?) case final no?) return no;
      return (200, {'said': backupSaid(fileNames)});
    }
    if (openKey == null) return (500, {'detail': brokeSaid});
    const backup = '/api/phone/backup';
    if (path.startsWith(backup)) return answerBackup('$method ${path.substring(backup.length)}', asked);
    if (more.has(method, path)) return more.answer(head, asked);
    if (typing case final typing? when FakeTyping.has(path)) return typing.answer(head, asked);
    if (FakeAdding.has(path)) return (imports ??= FakeAdding()).answer(head, asked);
    if (documents case final documents? when documents.has(path, alone: records == null)) {
      return documents.answer(head, asked);
    }
    if (labs case final labs? when labs.has(path)) return labs.answer(head, asked);
    if (records case final records? when records.has(path)) return records.answer(head, asked);
    if (meds case final meds? when path.contains('/phone/') || path.endsWith('/news/seen')) {
      return meds.answer(head, asked);
    }
    if (path.endsWith('/phone/overview')) return (200, meds_book.answered('none.overview'));
    if (method == 'DELETE') await removing?.future;
    if (method == 'DELETE') return _remove(int.parse(path.split('/').last), (asked as Map)['confirm_name'] as String);
    if (post) {
      if (noProfile case final no?) {
        noProfile = null;
        return no;
      }
      final name = (asked as Map)['name'] as String;
      if (name.isEmpty) return (400, {'detail': 'Type a name.'});
      final its = data!;
      if (its.ids case final ids? when ids.length == its.names.length) its.ids = [...ids, (ids.lastOrNull ?? 0) + 1];
      its.names.add(name);
      await step('profile');
      made?.call();
      return (201, {'id': its.numbers.last});
    }
    await saying?.future;
    if (noMe case final no?) return no;
    if (noNames || noNamesOnce) {
      noNamesOnce = false;
      return (200, {'profiles': 'none'});
    }
    return (
      200,
      {
        'profiles': [
          for (final (index, name) in data!.names.indexed) {'id': data!.numbers[index], 'name': name},
        ],
        'damaged': damaged,
      },
    );
  }

  /// What removing somebody is answered with instead, each once; with [removesAnyway] they're gone all the same.
  (int, Object)? noRemoving;
  bool removesAnyway = false;

  /// While it's set, removing takes that long.
  Completer<void>? removing;

  /// What it says afterwards.
  String? removedSaid;

  /// What the engine says of records it can't read.
  String? damaged;

  /// Why it doesn't say whose records there are, each time.
  (int, Object)? noMe;

  (int, Object?) _remove(int id, String name) {
    final no = noRemoving, at = data!.numbers.indexOf(id);
    noRemoving = null;
    if (no != null && !removesAnyway) return no;
    if (at < 0) return (404, {'detail': 'Not found.'});
    if (data!.names[at] != name) return (400, {'detail': "Type the profile's name exactly to confirm."});
    data!.remove(at);
    return no ?? (200, {'ok': true, 'said': removedSaid});
  }

  (int, Object?) _open(List<String> keys) {
    (int, Object?) no(String why) => (
      503,
      {
        'detail':
            {'space': noSpaceSaid, 'key': noKeySaid, 'newer': newerRecordsSaid, 'damaged': damagedSaid}[why] ??
            failedSaid,
        'why': why,
        'restored': _restored,
      },
    );
    if (openKey != null) return openKey == keys.first ? (200, {}) : no('failed');
    final fails = opensFail.isEmpty ? '' : opensFail.removeAt(0);
    if (fails.isNotEmpty && !fails.endsWith('!')) return no(fails);
    incoming = false;
    if (waiting?.key == keys.first) {
      replaced ??= data;
      data = waiting;
    } else {
      if (data != null && data!.names.isEmpty && !data!.unopened && !keys.contains(data!.key)) data = null;
      if (replaced != null && (data == null || (data!.unopened ? !keys.contains(data!.key) : data!.names.isEmpty))) {
        data = replaced;
        replaced = null;
      }
    }
    waiting = null;
    final opened = data ??= Kept(keys.first, []);
    if (!keys.contains(opened.key)) return no('key');
    if (fails.isNotEmpty) return no(fails.replaceAll('!', ''));
    opened.key = openKey = keys.first;
    if (opened.unopened) replaced = null;
    opened.unopened = false;
    return (200, {});
  }

  /// How often it was asked whose the backup is.
  int looked = 0;

  /// Why the file that was picked can't be read.
  (int, Object)? _notRead(String? password) {
    if (!incoming) return (500, {'detail': 'The backup could not be brought back.'});
    if (foreign) return (400, {'detail': 'Not a backup.', 'why': 'file'});
    if (filePassword == null || password == filePassword) return null;
    return (400, {'detail': (password ?? '').isEmpty ? needsSaid : wrongSaid, 'why': 'password'});
  }

  (int, Object?) _restore(_WorldChannel screen, String? password, {required bool replace}) {
    replaces.add(replace);
    if (openKey != null) {
      if (data!.names.isNotEmpty && !replace) return (409, {'detail': 'This phone already has records.'});
      openKey = null;
      screen.tell();
    }
    if (_notRead(password) case final no?) return no;
    incoming = false;
    // The person's own are the ones moved aside, while what's in the folder was brought back and hasn't opened
    final aside = data == null || data!.unopened || data!.names.isEmpty, own = aside ? replaced : data;
    final kept = !replace && own != null && own.names.isNotEmpty && fileKeys.contains(own.key);
    if (kept && aside) {
      data = replaced;
      replaced = null;
    }
    waiting = kept ? null : Kept(fileKeys.first, [...fileNames], unopened: true);
    return (200, {'keys': fileKeys, 'kept': kept, 'records': loaded['records']});
  }
}

class _WorldChannel extends FakeChannel {
  _WorldChannel(this.world) {
    readsWords = world.readsWords;
  }
  final World world;

  void tell() {
    if (closed) return;
    say(world.loaded);
    if (world.openKey != null) say({'event': 'ready', 'engine': world.madeFrom});
  }

  @override
  bool send(Uint8List bytes) {
    final before = sent.length;
    super.send(bytes);
    if (sent.length > before) unawaited(_answer(sent.last));
    return true;
  }

  Future<void> _answer((Map<String, Object?>, Uint8List) request) async {
    final (head, body) = request;
    if (head['event'] == 'zone') {
      world.log.add('zone ${world.pythonsZone = head['name'] as String}');
      return say({'event': 'zone', 'zone': world.pythonsZone});
    }
    final asked = body.isEmpty ? null : jsonDecode(utf8.decode(body));
    final (status, said) = await world._answer(this, head['method'] as String, head['path'] as String, asked, head);
    if (closed) return;
    said is Uint8List
        ? say({'id': head['id'], 'status': status, 'type': 'image/png'}, said)
        : answer(head['id'], status, said);
  }
}
