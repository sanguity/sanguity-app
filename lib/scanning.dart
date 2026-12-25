/// A paper on its way into a person's records, from the camera to the saved scan.
///
///   - The pages are plain files in the engine's temporary folder until they're saved or thrown away, and nowhere else: never in
///     the phone's gallery. What a run of the app left of them goes as the next one starts, which says so, and goes on saying
///     so at each start until somebody has read it.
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
import 'may_save.dart';
import 'opening.dart' show Profile;
import 'phone/phone.dart';
import 'when.dart';

/// As many as the engine takes for one document.
const mostPages = 100;

const goneSaid =
    'Sanguity closed before the pages you scanned were saved, so they are gone. If you still need them, scan them again.';
const maybeSavedSaid =
    "Sanguity closed while it was saving a scan. Look under More, then Documents: if it isn't there, scan the paper again.";
const notKeptSaid =
    "What you just scanned wasn't kept, as the scan had closed or was being saved. If you still need it, scan it again.";

/// Under these names it's kept on the phone what's still to be said.
enum _Lost {
  gone(goneSaid),
  maybeSaved(maybeSavedSaid),
  notKept(notKeptSaid);

  const _Lost(this.said);
  final String said;
}

String _overSaid(int over) =>
    "A scan holds $mostPages pages. ${over == 1 ? "The last one wasn't" : "The last $over weren't"} added. "
    'Save this one, then scan the rest.';

/// The engine's words for pages that are a document already, whichever Save made it one. (Should it ever say it otherwise, what
/// may be saved stays that.)
const hereAlreadySaid = "This scan is here already, so it wasn't saved again.";
const notMovedSaid = "Your phone couldn't get the pages ready, so nothing was saved. Try again.";

/// One page, as it's seen now.
class ScannedPage {
  ScannedPage._(this._file, this.look);
  File _file;
  int _as = _made++; // another one once it's turned
  static int _made = 0;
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
  bool _inScanner = false, _isTold = false;

  List<ScannedPage> get pages => List.unmodifiable(_pages);
  ScanStep get step => _step;
  bool get isFull => _pages.length >= mostPages;

  /// Whether the phone's own page for it is open: what's scanned there comes only once that closes.
  bool get inScanner => _inScanner;

  /// Why the last thing didn't work.
  String? get said => _said;

  /// What was sent and may be saved, by its pages as they were.
  final mayBe = MaySave();

  /// Whether the engine said that these pages, as they are now, are in the records already.
  bool get isHere => _pages.isNotEmpty && _here == _as;
  String? _here;

  /// Whether it has pages that aren't saved, or that nobody knows it of.
  bool get isUnsaved => _pages.isNotEmpty && !isHere;

  /// Whether these pages are others than those that may be saved, or in another order. The engine takes them for another
  /// document then; with another title or day alone it knows them again.
  bool get isAnother => mayBe.isAnother(_as);
  String get _as => [for (final page in _pages) page._as].join(' ');

  /// What it was saved as. [document] is its number, and null when that got lost.
  String? get title => _title;
  String? get document => _document;

  /// Makes a page of a [photo] the camera just took, which was seen as large as [seen] with the [frame] on it: the last page, or in
  /// the place of page [at]. [PhoneFailed] when it can't be.
  Future<void> take(String photo, {required Size seen, required Rect frame, ScannedPage? at}) async {
    final to = _in._newFile();
    _in._cutting.add(photo);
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
      if (_over) return _notKept(); // its folder is gone, so it couldn't be made
      rethrow;
    } finally {
      _in._cutting.remove(photo);
      _delete(File(photo));
    }
  }

  /// The camera couldn't take a photo, and said [why]: what to say of it, as a camera doesn't know that the phone is full. What
  /// it wrote of the photo goes.
  Future<PhoneFailed> noPhoto(PhoneFailed why) async {
    final hasRoom = await _in._phone.hasRoomForPage();
    _in._clearPhotos();
    return hasRoom ? why : PhoneFailed(noRoomForPhotoSaid);
  }

  /// As [take], with the phone's own page for it, which can come back with several. Whether it came back with any.
  Future<bool> takeOwn({ScannedPage? at}) async {
    final folder = Directory(_in._newFile().path);
    _scannerIs(open: true);
    PhoneFailed? why;
    try {
      // Before the first page: what's scanned there is on the phone only once it's closed, and if the app ends first, this is what
      // the next start tells it by
      folder.createSync(recursive: true);
      final many = await _in._phone.scanPages(folder.path);
      if (many == null || many == 0) return false;
      final files = [for (var n = 0; n < many; n++) File('${folder.path}/$n').renameSync(_in._newFile().path)];
      _add(files, at);
      return true;
    } on FileSystemException {
      why = PhoneFailed(photoSaid);
    } on PhoneFailed catch (e) {
      why = e;
    } finally {
      _delete(folder);
      _scannerIs(open: false, why: why);
    }
    if (!_over) throw why;
    if (why is! CameraOff) _notKept();
    return false;
  }

  void _scannerIs({required bool open, PhoneFailed? why}) {
    _inScanner = open;
    notifyListeners(); // first: whoever hears it from the other one may want to close this scan's page
    _in
      .._scannerFailed = why?.said
      .._tell();
  }

  /// Something scanned has no scan to go to any more.
  void _notKept() {
    if (!_isTold) _in._lose(_Lost.notKept);
  }

  void _add(List<File> files, ScannedPage? at) {
    if (_over || _step != ScanStep.pages) {
      files.forEach(_delete);
      return _notKept();
    }
    final List<ScannedPage> its;
    try {
      its = [for (final file in files) ScannedPage._(file, lookOf(file.readAsBytesSync()))];
    } catch (_) {
      files.forEach(_delete);
      throw PhoneFailed(photoSaid);
    }
    final index = at == null ? -1 : _pages.indexOf(at);
    if (index >= 0) _delete(_pages.removeAt(index)._file);
    final room = mostPages - _pages.length;
    _pages.insertAll(index < 0 ? _pages.length : index, its.take(room));
    for (final page in its.skip(room)) {
      _delete(page._file);
    }
    _said = its.length > room ? _overSaid(its.length - room) : null;
    if (_here != null) _in._keepNote();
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
        .._as = ScannedPage._made++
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
    if (_here != null) _in._keepNote();
    notifyListeners();
  }

  /// Saves the pages as one document. [day] is the paper's.
  Future<void> save({required String title, DateTime? day}) async {
    if (_step != ScanStep.pages || _pages.isEmpty) return;
    _step = ScanStep.saving;
    _said = null;
    notifyListeners();
    final as = _as;
    mayBe.sends();
    var refused = false;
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
      mayBe.ended(as, failure);
      if (failure.said == hereAlreadySaid) {
        _here = as;
        mayBe.known(as);
      }
      if (!failure.refused && !_in._scan.existsSync()) {
        _title = title.trim().isEmpty ? null : title;
        _step = ScanStep.saved;
      } else {
        _step = ScanStep.pages;
        refused = failure.notDone;
        if (refused) {
          _said = failure.said;
        } else {
          _in._changes.told(); // the lists may have it
        }
      }
    }
    mayBe.ends();
    if (_step == ScanStep.saved) mayBe.known();
    if (_in._ended) return; // the screen is gone, and the next one's start says what became of them
    _in._keepNote(); // before the pages are taken back: by their folder alone the next start would say that they're gone
    if (refused) _takeBack();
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

  /// The engine didn't take them, so they aren't being saved any more, also for the next start.
  void _takeBack() {
    try {
      for (final page in _pages) {
        page._file = page._file.renameSync(_in._newFile().path);
      }
      _delete(_in._scan);
    } catch (_) {} // each is still known, wherever it is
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
    _in._keepNote();
  }
}

/// The app's scans: one at a time. It tells when there's something [lost] to say, and when the phone's own scanner opens or closes.
class Scanning extends ChangeNotifier {
  /// [folder] is the app's own, and [cache] the one the phone may empty, where the camera leaves its photos.
  Scanning(this._phone, this._changes, {required String folder, required this._cache})
    : _tmp = '$folder/sanguity/tmp',
      _note = File('$folder/scan-lost');
  final Phone _phone;
  final Changes _changes;
  final String _tmp, _cache;
  final File _note; // the name of what's still to be said

  late final _files = Directory('$_tmp/scanning'); // each page's own
  late final _scan = Directory('$_tmp/scan'); // the engine's (server/phone_add.py)
  int _made = 0;
  Scan? _now;
  _Lost? _lost;
  String? _scannerFailed;
  final _cutting = <String>{}; // the photos that pages are being made of
  Future<void> _givingUp = Future.value();

  /// What became of pages that the last run of the app left, or that came too late, for the person to read.
  String? get lost => _lost?.said;

  /// They've read it.
  void saidLost() {
    _lost = null;
    _keepNote();
  }

  /// What the next start has to say. That a scan may be saved comes first: whatever became of its pages, to look is right.
  void _keepNote() {
    if (_ended) return;
    final now = _now, mayBe = now != null && !now._over && now.mayBe.isUnknown;
    final isHere = now != null && !now._over && now.isHere;
    if ((mayBe ? _Lost.maybeSaved : _lost)?.name ?? (isHere ? _here : null) case final what?) {
      try {
        _note.writeAsStringSync(what, flush: true);
      } catch (_) {} // then it's only said in this run
    } else {
      _delete(_note);
    }
  }

  /// In the note's place: the pages that are left are in the records, so that they're gone is nothing to say.
  static const _here = 'here';

  void _lose(_Lost what) {
    if (_ended) return;
    _lost = what;
    _keepNote();
    notifyListeners();
  }

  void _tell() {
    if (!_ended) notifyListeners();
  }

  bool _ended = false;

  @override
  void dispose() {
    _ended = true;
    super.dispose();
  }

  /// Whether there are pages that aren't saved, or may be on the phone's own scanner.
  bool get hasPages => (_now?.isUnsaved ?? false) || inScanner;

  /// Whether those of a scan can be in the records though nobody said that they are.
  bool get mayBeSaved => _now?.mayBe.holds ?? false;

  /// Whether the phone's own scanner is open over the app.
  bool get inScanner => _now?._inScanner ?? false;

  /// Why nothing came of it the last time.
  String? get scannerFailed => _scannerFailed;

  /// The person was told that the pages of this scan are lost: then so are those that still come.
  void saidNotSaved() => _now?._isTold = true;

  /// Once, as the app starts, before the engine does.
  void begin() {
    var areHere = false;
    try {
      final note = _note.readAsStringSync();
      _lost = _Lost.values.asNameMap()[note];
      areHere = note == _here;
    } catch (_) {} // there's none
    if (areHere) _delete(_note);
    if (_has(_scan)) {
      _lose(_Lost.maybeSaved);
    } else if (_has(_files) && _lost != _Lost.maybeSaved && !areHere) {
      _lose(_Lost.gone);
    }
    _clear();
    _clearPhotos();
  }

  /// The camera's own files, by the names they have in its package (ImageCaptureProxyApi.java) and, until they're whole, in
  /// AndroidX's library (FileUtil). One is left where the app ended as it was taken, or the phone was full.
  void _clearPhotos() {
    try {
      for (final it in Directory(_cache).listSync(followLinks: false)) {
        final name = it.uri.pathSegments.last;
        final its = name.startsWith('CAP') && name.endsWith('.jpg') || name.startsWith('CameraX');
        if (it is File && its && !_cutting.any((path) => path.endsWith('/$name'))) _delete(it);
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
