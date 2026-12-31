import 'package:material_ui/material_ui.dart';

import '../../icon.dart';
import '../../imports.dart';
import '../../intake.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../page.dart';
import '../whole.dart';
import 'asks.dart';

/// Said under the allergies a file would bring: what's added is found under Medications, Labs and so on, but these aren't.
const whereAllergiesAre = "Once added, they're under More, then Also saved. Keep your own note of them too.";

/// What a file would bring, in the engine's words. Any of them can come out of the file: they're plain text here. First what
/// has to be answered or looked at before it's added, then the records, and last the questions that can wait and which files
/// weren't read: these mostly say nothing to the person. Where no line at the top tells of such files, they're said there.
class ReviewBody extends StatefulWidget {
  const ReviewBody(this.one, {super.key, required this.keyOf, required this.saysWhy, required this.why});

  /// Its review is there.
  final OneImport one;

  /// A key for each question's card.
  final Key Function(String id) keyOf;

  /// Whether the engine's words about it are said here.
  final bool saysWhy;

  /// A key for those words.
  final Key why;

  @override
  State<ReviewBody> createState() => _ReviewBodyState();
}

class _ReviewBodyState extends State<ReviewBody> {
  /// The groups that are open, by name, so that a review that comes anew stays as it was; null: just the first.
  Set<String>? _open;

  /// Whether each question had to be answered as it was first here. Those come first, over the records, and stay where they
  /// are: an answer to one can make others wait no more.
  final _must = <String, bool>{};

  void _turn(String name) => setState(() {
    final open = _open ??= {?widget.one.review!.groups.firstOrNull?.name};
    if (!open.remove(name)) open.add(name);
  });

  @override
  Widget build(BuildContext context) {
    final it = widget.one.review!,
        open = _open ?? {?it.groups.firstOrNull?.name},
        small = Theme.of(context).textTheme.bodySmall;
    // "3 things can't be added. See below.": a file that wasn't read is among them
    final saysLeft = it.left != null;
    final days = switch ((it.from?.said(context), it.to?.said(context))) {
      (final from?, final to?) => from == to ? ', $from' : ', $from to $to',
      (final day?, _) || (_, final day?) => ', $day',
      _ => '',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Look.gap,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            Text('Check before adding', style: small),
            Heading(it.headline ?? it.title),
            if (_inShort(context, it.groups) case final said?) Text(said),
            // (several files have no name of their own)
            if (widget.one.title != it.title) Text(widget.one.title, style: small),
            Text('${it.title}$days'),
            if (it.already case final already?) Whole(already),
          ],
        ),
        if (it.left case final left?) Note(left),
        if (it.said case final said? when widget.saysWhy) Note(said, key: widget.why),
        if (it.hasUnknown) const Note(cantAskSaid),
        if (!saysLeft) ...unreadIn(it),
        ..._asks(it, must: true),
        ...toLookAt(it), // (whose records the files say they are is among them)
        for (final group in it.groups)
          _GroupCard(group, isOpen: open.contains(group.name), turn: () => _turn(group.name)),
        if (it.later case final later?) Whole(later, style: small),
        ..._asks(it, must: false),
        if (saysLeft) ...unreadIn(it),
        NotesOf(it, hasCards: false),
      ],
    );
  }

  List<Widget> _asks(Review it, {required bool must}) => [
    for (final ask in it.asks)
      if ((_must[ask.id] ??= ask.must) == must) AskCard(ask, widget.one, key: widget.keyOf(ask.id)),
  ];
}

/// That files weren't read: once it's added over all else, and before that where [ReviewBody] has it.
List<Widget> unreadIn(Review it) {
  final notes = [...it.notes.where((note) => note.unread)];
  return [
    for (final (index, note) in notes.indexed)
      // Whose words they are is said once
      note.read ? _Read(note, saysSo: index == 0 || !notes[index - 1].read) : Note(note.said),
  ];
}

/// The app's own other notes that are to be looked at.
List<Widget> toLookAt(Review it) => [
  for (final note in it.notes)
    if (note.open && !note.read && !note.unread) Note(note.said),
];

/// A note in the reader's words.
class _Read extends StatelessWidget {
  const _Read(this.note, {this.saysSo = false});
  final ReviewNote note;

  /// Whether it's said here that they're the reader's: else there's a heading over it.
  final bool saysSo;

  @override
  Widget build(BuildContext context) => Group(
    padding: const EdgeInsets.all(12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        note.open ? LucideIcon(Lucide.triangleAlert, color: Look.of(context).warn) : const LucideIcon(Lucide.info),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (saysSo) Text(noticedSaid, style: Theme.of(context).textTheme.bodySmall),
              Whole(note.said),
            ],
          ),
        ),
      ],
    ),
  );
}

const noticedSaid = 'Noticed while reading these files';

/// What there's to say of it besides its records. What the reader noticed is told apart from the app's own words, as it can
/// have a file's words in it. What needs no look is folded, where there's more than one of it.
class NotesOf extends StatefulWidget {
  const NotesOf(this.it, {super.key, this.hasCards = true});
  final Review it;

  /// Whether what stands over the records is here too: [unreadIn] and [toLookAt].
  final bool hasCards;

  @override
  State<NotesOf> createState() => _NotesOfState();
}

class _NotesOfState extends State<NotesOf> {
  bool _isOpen = false;

  @override
  Widget build(BuildContext context) {
    final all = widget.it.notes.where((note) => !note.unread);
    final folded = all.where((note) => !note.open).length, folds = folded > 1;
    // Where they're folded, what's in there has its own heading
    List<Widget> parts(Iterable<ReviewNote> notes) => [
      for (final note in notes)
        if (!note.read)
          if (!note.open) Whole(note.said) else if (widget.hasCards) Note(note.said),
      if (notes.any((note) => note.read)) const Heading(noticedSaid, small: true),
      for (final note in notes)
        if (note.read) _Read(note),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Look.gap,
      children: [
        if (widget.hasCards) ...unreadIn(widget.it),
        ...parts(folds ? all.where((note) => note.open) : all),
        if (folds) ...[
          Group(
            padding: EdgeInsets.zero,
            child: _Fold(
              isOpen: _isOpen,
              turn: () => setState(() => _isOpen = !_isOpen),
              children: [Expanded(child: Text('$folded notes about this file'))],
            ),
          ),
          if (_isOpen) ...parts(all.where((note) => !note.open)),
        ],
      ],
    );
  }
}

/// The line that a tap opens or closes what's under it with.
class _Fold extends StatelessWidget {
  const _Fold({required this.isOpen, required this.turn, required this.children});
  final bool isOpen;
  final VoidCallback turn;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      header: true,
      expanded: isOpen,
      child: InkWell(
        onTap: turn,
        child: Padding(
          padding: const EdgeInsets.all(Look.edge),
          child: Row(
            spacing: 10,
            children: [
              ...children,
              RotatedBox(quarterTurns: isOpen ? 2 : 0, child: const LucideIcon(Lucide.chevronDown)),
            ],
          ),
        ),
      ),
    ),
  );
}

/// By the engine's names for the groups: one of them, and more than one.
const _words = {
  'Lab results': ('lab result', 'lab results'),
  'Vital signs': ('vital sign', 'vital signs'),
  'Medications': ('medication', 'medications'),
  'Pharmacy fills': ('pharmacy fill', 'pharmacy fills'),
  'Visits': ('visit', 'visits'),
  'Conditions': ('condition', 'conditions'),
  'Allergies': ('allergy', 'allergies'),
  'Vaccines': ('vaccine', 'vaccines'),
  'Procedures': ('procedure', 'procedures'),
  'Imaging and other reports': ('report', 'imaging and other reports'),
  'Letters and notes': ('letter or note', 'letters and notes'),
  'Messages': ('message', 'messages'),
  'Calls and chart activity': ('call or chart entry', 'calls and chart entries'),
  'Appointments': ('appointment', 'appointments'),
  'Family history': ('entry of family history', 'entries of family history'),
};

/// So many kinds the line under the headline names.
const _named = 4;

String _count(BuildContext context, int n) => MaterialLocalizations.of(context).formatDecimal(n);

/// What's in it, in one line; null: nothing that has a name here.
String? _inShort(BuildContext context, List<ReviewGroup> groups) {
  final known = [
    for (final group in groups)
      if (_words[group.name] case (final one, final many)) '${_count(context, group.n)} ${group.n == 1 ? one : many}',
  ];
  if (known.isEmpty) return null;
  // (what's said about the person is no record)
  final hasMore =
      known.length > _named || groups.any((it) => !_words.containsKey(it.name) && !it.name.startsWith('About '));
  return [...known.take(_named), if (hasMore) 'and more'].join(', ');
}

/// By the engine's names for the groups; one it may yet get has a plain icon.
(Lucide, Color) _iconOf(String group, Look look) => switch (group) {
  'Lab results' => (Lucide.testTubeDiagonal, look.lab),
  'Medications' || 'Pharmacy fills' => (Lucide.pill, look.document),
  'Visits' || 'Appointments' => (Lucide.stethoscope, look.visit),
  'Vaccines' => (Lucide.syringe, look.document),
  'Procedures' => (Lucide.bandage, look.document),
  'Imaging and other reports' => (Lucide.scanLine, look.imaging),
  'Letters and notes' => (Lucide.fileText, look.document),
  'Messages' => (Lucide.messageSquare, look.message),
  'Family history' => (Lucide.user, look.document),
  _ when group.startsWith('About ') => (Lucide.user, look.document), // the person's name follows
  _ => (Lucide.clipboard, look.document),
};

class _GroupCard extends StatelessWidget {
  const _GroupCard(this.group, {required this.isOpen, required this.turn});
  final ReviewGroup group;
  final bool isOpen;
  final VoidCallback turn;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    final (icon, colour) = _iconOf(group.name, Look.of(context));
    return Group(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Fold(
            isOpen: isOpen,
            turn: turn,
            children: [
              LucideIcon(icon, color: colour),
              Expanded(child: Text(group.name, style: styles.titleMedium)),
              Text(_count(context, group.n), style: styles.titleMedium),
            ],
          ),
          if (group.name == 'Allergies')
            Padding(
              padding: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  LucideIcon(Lucide.triangleAlert, color: Look.of(context).warn),
                  const Expanded(child: Text(whereAllergiesAre)),
                ],
              ),
            ),
          if (isOpen) ...[
            for (final (index, row) in group.rows.indexed) ...[
              _Row(row),
              if (group.more > 0 || index < group.rows.length - 1)
                const Divider(indent: Look.edge, endIndent: Look.edge),
            ],
            if (group.more > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(Look.edge, 12, Look.edge, 0),
                child: Text('and ${_count(context, group.more)} more', style: styles.bodySmall),
              ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.row);
  final ReviewRow row;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    final value = row.value == null ? null : Whole(row.value!, style: styles.titleMedium);
    // A long one, or large letters, needs the whole line
    final isBelow = (row.value?.length ?? 0) * MediaQuery.textScalerOf(context).scale(1) > 16;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Look.edge, vertical: 10),
        child: Row(
          spacing: 12,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Whole(row.what),
                  if (isBelow) ?value,
                  if (row.day case final day?) Text(day.said(context), style: styles.bodySmall),
                  if (row.ahead)
                    Text('Dated after today', style: styles.bodySmall!.copyWith(color: Look.of(context).warn)),
                ],
              ),
            ),
            if (!isBelow) ?value,
          ],
        ),
      ),
    );
  }
}
