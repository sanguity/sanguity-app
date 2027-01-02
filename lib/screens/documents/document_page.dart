import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LockState;

import '../../changes.dart';
import '../../document_copy.dart';
import '../../documents.dart';
import '../../html_text.dart' show NoteText;
import '../../icon.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../opening.dart' show Profile;
import '../../phone/phone.dart';
import '../../plain_note.dart';
import '../../shown.dart';
import '../dated_row.dart';
import '../frame.dart';
import '../labs/parts.dart' show Lined;
import '../page.dart';
import '../records_around.dart';
import '../shape.dart';
import '../timeline/card.dart';
import '../timeline/record_line.dart';
import '../whole.dart';
import 'document_pages.dart';
import 'reading_words.dart';

/// One document: what's known of it, a copy of its file to save, and its pages or its text.
class DocumentPage extends StatefulWidget {
  const DocumentPage({
    super.key,
    required this.profile,
    required this.id,
    required this.title,
    required this.documents,
    required this.lock,
    required this.changes,
    required this.phone,
    required this.folder,
  });
  final Profile profile;
  final String id;

  /// As it was where it's opened from: it shows until the document is there.
  final String title;
  final Documents documents;
  final Lock lock;
  final Changes changes;
  final Phone phone;

  /// The app's own folder on the phone.
  final String folder;

  @override
  State<DocumentPage> createState() => _DocumentPageState();
}

class _DocumentPageState extends State<DocumentPage> {
  late final _document = Shown(widget.lock, () => widget.documents.one(widget.id));
  late final _copy = DocumentCopy(widget.documents, widget.id, widget.phone, widget.lock, folder: widget.folder);
  late final _reading = ReadingWords(widget.lock, widget.documents)..addListener(_readOn);
  late final _note = PlainNote(widget.lock, _copy);
  bool _noteIsAsked = false;
  (NoteText, List<Widget>)? _noteParts;
  final _scroll = ScrollController();
  String? _wasReading;

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_again);
    _document.addListener(_readNote);
    unawaited(_document.again());
    unawaited(_reading.again());
  }

  @override
  void dispose() {
    widget.changes.removeListener(_again);
    _document.dispose();
    _reading.dispose();
    _note.dispose();
    _copy.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _again() => unawaited(_document.again());

  static bool _isNote(DocumentWords it) => it.isHtml && it.shown == ShownAs.no && it.saves;

  /// Once: a document's file stays as it is.
  void _readNote() {
    final it = _document.now;
    if (_noteIsAsked || it == null || !_isNote(it)) return;
    _noteIsAsked = true;
    unawaited(_note.again());
  }

  /// A long one's are worked out once.
  List<Widget> _partsOf(NoteText note) {
    if (_noteParts case (final its, final parts) when identical(its, note)) return parts;
    final parts = [
      for (final said in [plainSaid, ...note.said]) _one(Text(said)),
      ...textOf(note.text),
    ];
    _noteParts = (note, parts);
    return parts;
  }

  /// The words of one more document were read: this one's may have been, where it says something of them.
  void _readOn() {
    final now = _reading.now?.said, before = _wasReading;
    _wasReading = now;
    if (before != null && _document.now?.wordsSaid != null) _again();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_document, _note]),
    builder: (context, _) {
      final it = _document.now, title = it?.title ?? widget.title;
      return RecordPage(
        profile: widget.profile,
        title: title,
        child: LongPage(
          controller: _scroll,
          parts: [
            _one(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [Heading(title), if (it != null) Text(it.day.said(context))],
              ),
            ),
            ...switch ((it, _document.broken)) {
              (final it?, _) => _parts(it),
              (_, final broken?) when broken.refused && !broken.damaged => [_one(Said(broken.said))],
              (_, final broken?) => [_one(Broken(broken, tryAgain: _again))],
              _ => [_one(const GreyShape(lines: 5, hasCard: false))],
            },
          ],
        ),
      );
    },
  );

  static Widget _one(Widget part) => SliverToBoxAdapter(child: part);

  List<Widget> _parts(DocumentWords it) => [
    ...linesOf(it.lines),
    // Of a page that was scanned, or a file by itself, the record has the same title and day: said once, over this
    if (it.records case [final record] when record.title == it.title && record.day.day == it.day.day)
      _one(
        Group(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: ListTile(
            title: const Text('Its record on the Timeline'),
            trailing: const LucideIcon(Lucide.arrowRight),
            onTap: () => RecordsAround.of(context).open(context, id: record.id, title: record.title),
          ),
        ),
      )
    else if (it.records.isNotEmpty)
      LongGroup(
        padding: const EdgeInsets.only(top: Look.edge, bottom: 4),
        count: it.records.length + 1,
        row: (context, index) {
          if (index == 0) {
            return const Padding(
              padding: EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 4),
              child: Heading('Belongs to', small: true),
            );
          }
          final record = it.records[index - 1];
          return Lined(
            isFirst: index == 1,
            child: DatedRow(
              title: record.title,
              day: record.day,
              open: () => RecordsAround.of(context).open(context, id: record.id, title: record.title),
            ),
          );
        },
      ),
    if (it.wordsSaid case final said?) _one(Text(said, style: Theme.of(context).textTheme.bodySmall)),
    if (it.shown == ShownAs.no && it.said != null && !(_isNote(it) && _note.broken == null)) _one(Text(it.said!)),
    if (it.saves) _one(_SaveCopy(it, _copy)),
    // Before a text, whose end may be far
    if (it.shown == ShownAs.text && it.said != null) _one(Text(it.said!)),
    if (it.text case final text?) ...textOf(text),
    if (_isNote(it) && _note.broken == null)
      if (_note.now case final note?) ..._partsOf(note) else _one(const GreyShape(lines: 5, hasCard: false)),
    if (it.shown == ShownAs.pages)
      DocumentPages(
        id: widget.id,
        title: it.title,
        count: it.pages,
        documents: widget.documents,
        lock: widget.lock,
        scroll: _scroll,
      ),
  ];
}

class _SaveCopy extends StatelessWidget {
  const _SaveCopy(this.it, this.copy);
  final DocumentWords it;
  final DocumentCopy copy;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: copy,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Text(it.sharedSaid),
        OutlinedButton(
          onPressed: copy.isFree ? RecordsAround.maybeOf(context)?.instead ?? () => unawaited(copy.save()) : null,
          child: Whole(it.size == null ? 'Save a copy' : 'Save a copy (${it.size})', textAlign: TextAlign.center),
        ),
        if (copy.said case final said?) Said(said),
      ],
    ),
  );
}
