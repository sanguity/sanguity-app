/// A paper on its way into a person's records, from the camera to the saved scan.
///
///   - The pages are plain files in the engine's temporary folder until they're saved or thrown away, and nowhere else: never in
///     the phone's gallery. What a run of the app left of them goes as the next one starts, which says so.
///   - While pages are taken, turned and put in order each has a file of its own in one folder. To save them they're moved to
///     another, as the engine wants them: scan/0, 1, … and nothing else. It's told how many the person sees, and takes no
///     other number.
///   - After an answer that got lost that folder says whether they were saved: the engine takes it away once they are.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'changes.dart';
import 'engine/answer.dart';
import 'engine/engine.dart';
import 'jpeg.dart';
import 'opening.dart' show Profile;
import 'phone/phone.dart';
import 'when.dart';

/// As many as the engine takes for one document.
const mostPages = 100;

const goneSaid =
    'Sanguity closed before the pages you scanned were saved, so they are gone. If you still need them, scan them again.';
const maybeSavedSaid =
    "Sanguity closed while it was saving a scan. Look under More, then Documents: if it isn't there, scan the paper again.";
const notMovedSaid = "Your phone couldn't get the pages ready, so nothing was saved. Try again.";

/// One page, as it's seen now.
class ScannedPage {
  ScannedPage._(this._file, this.look);
  File _file;
  JpegLook look;

  /// The JPEG.
  Uint8List read() => _file.readAsBytesSync();
}

enum ScanStep { pages, saving, saved }

/// One scan of one person's.
class Scan extends ChangeNotifier {
  Scan._(this._in, this._engine, this.profile);
  final Scanning _in;
  final Engine _engine;

  /// Whose records it's for.
  final Profile profile;

  final _pages = <ScannedPage>[];
  ScanStep _step = ScanStep.pages;
  String? _said, _title, _document;
  bool _left = false, _over = false;

  List<ScannedPage> get pages => List.unmodifiable(_pages);
  ScanStep get step => _step;
  bool get isFull => _pages.length >= mostPages;

  /// Why the last thing didn't work.
  String? get said => _said;

  /// What it was saved as. [document] is its number, and null when that got lost.
  String? get title => _title;
  String? get document => _document;

  /// Makes a page of a [photo] the camera just took, which was seen as large as [seen] with the [frame] on it: the last page, or in
  /// the place of page [at]. [PhoneFailed] when it can't be.
  Future<void> take(String photo, {required Size seen, required Rect frame, ScannedPage? at}) async {
    final to = _in._newFile();
    try {
      final JpegLook look;
      try {
        look = lookOf(File(photo).readAsBytesSync());
      } catch (_) {
        throw PhoneFailed(photoSaid);
      }
      final part = partOf(Size(look.width.toDouble(), look.height.toDouble()), seen: seen, frame: frame);
      await _in._phone.cutPage(photo, to.path, part: part);
      _add([to], at);
    } catch (_) {
      _delete(to);
      rethrow;
    } finally {
      _delete(File(photo));
    }
  }

  /// As [take], with the phone's own page for it, which can come back with several. Whether it came back with any.
  Future<bool> takeOwn({ScannedPage? at}) async {
    final folder = Directory(_in._newFile().path);
    try {
      final many = await _in._phone.scanPages(folder.path);
      if (many == null || many == 0) return false;
      final files = [for (var n = 0; n < many; n++) File('${folder.path}/$n').renameSync(_in._newFile().path)];
      _add(files, at);
      return true;
    } on FileSystemException {
      throw PhoneFailed(photoSaid);
    } finally {
      _delete(folder);
    }
  }

  void _add(List<File> files, ScannedPage? at) {
    if (_over || _step != ScanStep.pages) return files.forEach(_delete); // it was given up meanwhile
    final List<ScannedPage> its;
    try {
      its = [for (final file in files) ScannedPage._(file, lookOf(file.readAsBytesSync()))];
    } catch (_) {
      files.forEach(_delete);
      throw PhoneFailed(photoSaid);
    }
    final index = at == null ? -1 : _pages.indexOf(at);
    if (index >= 0) _delete(_pages.removeAt(index)._file);
    _pages.insertAll(index < 0 ? _pages.length : index, its);
    for (final page in _pages.skip(mostPages)) {
      _delete(page._file);
    }
    if (_pages.length > mostPages) _pages.length = mostPages;
    _said = null;
    notifyListeners();
  }

  /// A quarter to the right.
  void turn(ScannedPage page) => _change(() {
    final now = _in._newFile();
    try {
      final jpeg = turned(page.read(), page.look.turns + 1);
      now.writeAsBytesSync(jpeg, flush: true);
      final before = page._file;
      page
        ..look = lookOf(jpeg)
        .._file = now;
      _delete(before);
    } catch (_) {
      _delete(now); // the page is as it was
      _said = "The page couldn't be turned. Try again.";
    }
  });

  /// [by] places down, or up.
  void move(ScannedPage page, int by) => _change(() {
    final from = _pages.indexOf(page), to = from + by;
    if (from < 0 || to < 0 || to >= _pages.length) return;
    _pages
      ..removeAt(from)
      ..insert(to, page);
  });

  void delete(ScannedPage page) => _change(() {
    if (_pages.remove(page)) _delete(page._file);
  });

  void _change(VoidCallback what) {
    if (_step != ScanStep.pages) return;
    _said = null;
    what();
    notifyListeners();
  }

  /// Saves the pages as one document. [day] is the paper's.
  Future<void> save({required String title, DateTime? day}) async {
    if (_step != ScanStep.pages || _pages.isEmpty) return;
    _step = ScanStep.saving;
    _said = null;
    notifyListeners();
    await _in._givingUp; // or the engine would take these away for the ones before
    try {
      _layOut();
      final sent = {
        'title': title.trim().isEmpty ? null : title,
        'day': day == null ? null : isoDay(day),
        'pages': _pages.length,
      };
      final answer = await _engine.post('/api/profiles/${profile.id}/phone/scan', sent);
      final it = readAnswer(answer, (it) => (doc: it['doc'] as String, title: it['title'] as String));
      _document = it.doc;
      _title = it.title;
      _step = ScanStep.saved;
    } on FileSystemException {
      _said = notMovedSaid; // its own words hold a path
      _step = ScanStep.pages;
    } catch (error) {
      final failure = Failure(error);
      if (!failure.refused && !_in._scan.existsSync()) {
        _title = title.trim().isEmpty ? null : title;
        _step = ScanStep.saved;
      } else {
        _said = failure.said;
        _step = ScanStep.pages;
      }
    }
    if (_in._ended) return; // the screen is gone, and the next one's start says what became of them
    if (_step == ScanStep.saved) {
      _over = true;
      _pages.clear();
      _in
        .._clear()
        .._changes.told();
    } else if (_left) {
      return giveUp();
    }
    notifyListeners();
  }

  /// All in their order, and nothing else in there: the folder has its name once it's whole.
  void _layOut() {
    final part = Directory(_in._newFile().path)..createSync();
    for (final (index, page) in _pages.indexed) {
      page._file = page._file.renameSync('${part.path}/$index'); // (after one that fails, each is still known)
    }
    _delete(_in._scan);
    part.renameSync(_in._scan.path);
    for (final (index, page) in _pages.indexed) {
      page._file = File('${_in._scan.path}/$index');
    }
  }

  /// The person left its page. What's being saved is saved, and else the pages are thrown away.
  void giveUp() {
    if (_over) return;
    if (_step == ScanStep.saving) {
      _left = true;
      return;
    }
    _over = true;
    final hadSome = _pages.isNotEmpty;
    _pages.clear();
    _in._clear();
    if (hadSome) {
      _in._givingUp = _engine.post('/api/phone/scan/done', const <String, Object?>{}).then((_) {}, onError: (_) {});
    }
    if (identical(_in._now, this)) _in._now = null;
  }
}

/// The app's scans: one at a time.
class Scanning {
  /// [folder] is the app's own, and [cache] the one the phone may empty, where the camera leaves its photos.
  Scanning(this._phone, this._changes, {required String folder, required this._cache}) : _tmp = '$folder/sanguity/tmp';
  final Phone _phone;
  final Changes _changes;
  final String _tmp, _cache;

  late final _files = Directory('$_tmp/scanning'); // each page's own
  late final _scan = Directory('$_tmp/scan'); // the engine's (server/phone_add.py)
  int _made = 0;
  Scan? _now;
  String? _lost;
  Future<void> _givingUp = Future.value();

  /// What became of the pages that the last run of the app left, for the person to read.
  String? get lost => _lost;

  void saidLost() => _lost = null;

  bool _ended = false;

  void dispose() => _ended = true;

  /// Whether there are pages that aren't saved.
  bool get hasPages => _now?._pages.isNotEmpty ?? false;

  /// Once, as the app starts, before the engine does.
  void begin() {
    if (_has(_scan)) {
      _lost = maybeSavedSaid;
    } else if (_has(_files)) {
      _lost = goneSaid;
    }
    _clear();
    try {
      // The camera's own names for them (ImageCaptureProxyApi.java). One is left where the app ended as it was taken
      for (final it in Directory(_cache).listSync(followLinks: false)) {
        final name = it.uri.pathSegments.last;
        if (it is File && name.startsWith('CAP') && name.endsWith('.jpg')) _delete(it);
      }
    } catch (_) {} // there's no such folder
  }

  /// Another one, for this person's records.
  Scan start(Engine engine, Profile profile) {
    _now?.giveUp();
    return _now = Scan._(this, engine, profile);
  }

  static bool _has(Directory folder) {
    try {
      return folder.listSync(followLinks: false).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  void _clear() => [_files, _scan].forEach(_delete);

  File _newFile() {
    try {
      _files.createSync(recursive: true);
    } catch (_) {} // then what's to be there fails, and says so
    return File('${_files.path}/${_made++}');
  }
}

void _delete(FileSystemEntity it) {
  try {
    it.deleteSync(recursive: true);
  } catch (_) {} // there's none, or the phone won't: then at the next start
}

/// So much more than the frame is kept around it, of its width and height: nobody holds a phone that still.
const _around = .02;

/// The part of a [photo], in fractions of it, that was in the [frame], itself in fractions of what was [seen]. Both show the
/// same middle, and the photo at least as much, as it has all that the camera sees.
Rect partOf(Size photo, {required Size seen, required Rect frame}) {
  final scale = math.min(photo.width / seen.width, photo.height / seen.height);
  final width = seen.width * scale / photo.width, height = seen.height * scale / photo.height;
  double across(double at) => ((1 - width) / 2 + at * width).clamp(0.0, 1.0);
  double down(double at) => ((1 - height) / 2 + at * height).clamp(0.0, 1.0);
  final dx = frame.width * _around, dy = frame.height * _around;
  return Rect.fromLTRB(
    across(frame.left - dx),
    down(frame.top - dy),
    across(frame.right + dx),
    down(frame.bottom + dy),
  );
}
