import 'package:material_ui/material_ui.dart';

import '../../hospital/from_hospital.dart';
import '../../icon.dart';
import '../../imports.dart';
import '../../intake.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../fold.dart';
import '../page.dart';
import '../timeline/timeline_list.dart' show whereReadingsAre;
import '../whole.dart';
import 'asks.dart';

/// Said under the allergies a file would bring: what's added is found under Medications, Labs and so on, but these aren't.
const whereAllergiesAre =
    "Once added, they're in Records, under Allergies and conditions. Keep your own note of them too: records can miss some.";

/// The same, once they were.
const whereAllergiesAreNow =
    "They're in Records, under Allergies and conditions. Keep your own note of them too: records can miss some.";

/// Where nobody here knows whether any came, as after a restart.
const ifAllergiesCame =
    "If it had allergies, they're in Records, under Allergies and conditions. Keep your own note of them too: records can miss some.";

/// What a file would bring, in the engine's words. Any of them can come out of the file: they're plain text here. First which
/// files weren't read, and what has to be answered or looked at before it's added; then the records, and under them the
/// questions that can wait. While it's being added the order stays.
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
    final open = _open ??= _first(widget.one.review!);
    if (!open.remove(name)) open.add(name);
  });

  /// Those that are open to begin with: the first, and what's to be looked at.
  static Set<String> _first(Review it) => {
    ?it.groups.firstOrNull?.name,
    for (final group in it.groups)
      if (Review.isMore(group) || group.rows.any((row) => row.ahead)) group.name,
  };

  /// Why it wasn't added by itself, where nothing the engine says is what stopped it.
  static List<String> _whys(Review it) => [
    if (it.asks.isEmpty &&
        !it.hasUnknown &&
        it.said == null &&
        !it.notes.any((note) => note.unread || note.open && !note.read)) ...[
      if (it.hasAhead) 'Something here is dated after today. Check the days before you add it.',
      if (it.hasMore) 'This brings more than records. Look at it before you add it.',
    ],
  ];

  @override
  Widget build(BuildContext context) {
    final it = widget.one.review!, open = _open ?? _first(it), small = Theme.of(context).textTheme.bodySmall;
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
            Text(_kindAndDays(context, it, from: widget.one.from?.hospital)),
            if (it.already case final already?) Whole(already),
          ],
        ),
        for (final why in _whys(it)) Note(why),
        if (it.left case final left? when it.isExport) Note(left),
        if (it.said case final said? when widget.saysWhy) Note(said, key: widget.why),
        if (it.hasUnknown) const Note(cantAskSaid),
        ...unreadIn(it), // before anything is answered
        ..._asks(it, must: true),
        ...toLookAt(it), // (whose records the files say they are is among them)
        if (!it.isExport) LeftOut(it, it, isAll: true),
        for (final group in it.groups)
          _GroupCard(group, isOpen: open.contains(group.name), turn: () => _turn(group.name)),
        if (it.later case final later?) Whole(later, style: small),
        ..._asks(it, must: false),
        NotesOf(it, hasCards: false, hasRead: it.isExport),
      ],
    );
  }

  List<Widget> _asks(Review it, {required bool must}) => [
    for (final ask in it.asks)
      if ((_must[ask.id] ??= ask.must) == must) AskCard(ask, widget.one, key: widget.keyOf(ask.id)),
  ];
}

/// What kind of file it is, or which hospital it's [from], and from when to when its records are.
String _kindAndDays(BuildContext context, Review it, {String? from}) =>
    (from ?? it.title) +
    switch ((it.from?.said(context), it.to?.said(context))) {
      (final from?, final to?) => from == to ? ', $from' : ', $from to $to',
      (final day?, _) || (_, final day?) => ', $day',
      _ => '',
    };

/// That files weren't read, over all else: before it's added and after.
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

/// Of what was added, the app's own notes that need no look: whose records the files say they are is one, and nothing else on
/// the page may tell that it was another person's of that first name. So they're never folded. The engine lets go of them as
/// it adds: [added] is its review before that, or null.
List<Widget> ownNotes(Review? added, Review saved) => [
  for (final said in {
    for (final it in [?added, saved])
      for (final note in it.notes)
        if (!note.open && !note.read && !note.unread) note.said,
  })
    Whole(said),
];

/// What of a file isn't added, and what else its reader noticed that's to be looked at: all of it, or the first few
/// and the others at a tap. Nothing, where there's none of it.
class LeftOut extends StatefulWidget {
  const LeftOut(this.added, this.saved, {super.key, this.isAll = false});

  /// Its review before it was added, which alone has the sentence about what's left out; null: nobody here has it.
  final Review? added;

  /// Its review as it is now: the same one, while it's checked.
  final Review saved;

  /// Whether none of it waits for a tap: while it's checked nothing may be missed.
  final bool isAll;

  @override
  State<LeftOut> createState() => _LeftOutState();
}

class _LeftOutState extends State<LeftOut> {
  static const _few = 3;
  late bool _all = widget.isAll;

  @override
  Widget build(BuildContext context) {
    final left = widget.added?.left, small = Theme.of(context).textTheme.bodySmall;
    final said = {
      for (final it in [?widget.added, widget.saved])
        for (final note in it.notes)
          if (note.read && note.open && !note.unread) note.said,
    };
    if (left == null && said.isEmpty) return const SizedBox.shrink();
    final shown = _all || said.length <= _few ? said : said.take(_few);
    return Group(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              LucideIcon(Lucide.triangleAlert, color: Look.of(context).warn),
              const Expanded(child: Heading(leftHeadingSaid, small: true)),
            ],
          ),
          if (left != null) Whole(left),
          // Whose words they are, as a file's own can be among them
          if (said.isNotEmpty) Text(OfHospital.noticed(context), style: small),
          for (final (index, note) in shown.indexed) ...[if (index > 0) const Divider(), Whole(note)],
          if (shown.length < said.length)
            OutlinedButton(
              onPressed: () => setState(() => _all = true),
              child: Text('Show all ${_count(context, said.length)}'),
            ),
        ],
      ),
    );
  }
}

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
              if (saysSo) Text(OfHospital.noticed(context), style: Theme.of(context).textTheme.bodySmall),
              Whole(note.said),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Over what isn't added, and what else is to be looked at.
const leftHeadingSaid = 'Left out, or to look at';

const noticedSaid = 'Noticed while reading these files', noticedInRecordsSaid = 'Noticed while reading these records';

/// Around a page about what came from a hospital: nobody there has picked a file, so the app's own words don't speak of one.
class OfHospital extends InheritedWidget {
  const OfHospital(this.isIt, {super.key, required super.child});
  final bool isIt;

  static bool _isIt(BuildContext context) => context.dependOnInheritedWidgetOfExactType<OfHospital>()?.isIt ?? false;
  static String noticed(BuildContext context) => _isIt(context) ? noticedInRecordsSaid : noticedSaid;
  static String folded(BuildContext context, int n) =>
      '$n notes about ${_isIt(context) ? 'these records' : 'this file'}';

  @override
  bool updateShouldNotify(OfHospital old) => old.isIt != isIt;
}

/// What there's to say of it besides its records. What the reader noticed is told apart from the app's own words, as it can
/// have a file's words in it. What needs no look is folded, where there's more than one of it.
class NotesOf extends StatefulWidget {
  const NotesOf(this.it, {super.key, this.hasCards = true, this.hasRead = true});
  final Review it;

  /// Whether what stands over the records is here too: [unreadIn] and [toLookAt].
  final bool hasCards;

  /// Whether what [LeftOut] has is here too.
  final bool hasRead;

  @override
  State<NotesOf> createState() => _NotesOfState();
}

class _NotesOfState extends State<NotesOf> {
  bool _isOpen = false;

  @override
  Widget build(BuildContext context) {
    final all = widget.it.notes.where((note) => !note.unread && (widget.hasRead || !note.read || !note.open));
    final folded = all.where((note) => !note.open).length, folds = folded > 1;
    // Where they're folded, what's in there has its own heading
    List<Widget> parts(Iterable<ReviewNote> notes) => [
      for (final note in notes)
        if (!note.read)
          if (!note.open) Whole(note.said) else if (widget.hasCards) Note(note.said),
      if (notes.any((note) => note.read)) Heading(OfHospital.noticed(context), small: true),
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
              children: [Expanded(child: Text(OfHospital.folded(context, folded)))],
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

/// So many kinds the line under the headline names.
const _named = 4;

String _count(BuildContext context, int n) => MaterialLocalizations.of(context).formatDecimal(n);

/// What's in it, in one line; null: nothing that has a name here.
String? _inShort(BuildContext context, List<ReviewGroup> groups) {
  final known = [
    for (final group in groups)
      if (recordKinds[group.name] case (final one, final many))
        '${_count(context, group.n)} ${group.n == 1 ? one : many}',
  ];
  if (known.isEmpty) return null;
  // (what's said about the person is no record)
  final hasMore =
      known.length > _named || groups.any((it) => !recordKinds.containsKey(it.name) && !it.name.startsWith('About '));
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

List<Widget> _nameAndCount(BuildContext context, ReviewGroup group) {
  final style = Theme.of(context).textTheme.titleMedium;
  final (icon, colour) = _iconOf(group.name, Look.of(context));
  return [
    LucideIcon(icon, color: colour),
    Expanded(child: Text(group.name, style: style)),
    Text(_count(context, group.n), style: style),
  ];
}

/// The first of them, and how many more there are.
List<Widget> _rowsOf(BuildContext context, ReviewGroup group) => [
  for (final (index, row) in group.rows.indexed) ...[
    _Row(row),
    if (group.more > 0 || index < group.rows.length - 1) const Divider(indent: Look.edge, endIndent: Look.edge),
  ],
  if (group.more > 0)
    Padding(
      padding: const EdgeInsets.fromLTRB(Look.edge, 12, Look.edge, 0),
      child: Text('and ${_count(context, group.more)} more', style: Theme.of(context).textTheme.bodySmall),
    ),
];

/// Under the allergies, with the sign.
class _AllergiesSaid extends StatelessWidget {
  const _AllergiesSaid(this.said);
  final String said;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        LucideIcon(Lucide.triangleAlert, color: Look.of(context).warn),
        Expanded(child: Text(said)),
      ],
    ),
  );
}

/// What was added, by kind, and how many of each: a line for each kind.
class KindsOf extends StatelessWidget {
  const KindsOf(this.groups, {super.key});
  final List<ReviewGroup> groups;

  @override
  Widget build(BuildContext context) => Group(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, group) in groups.indexed) ...[
          if (index > 0) const Divider(indent: Look.edge, endIndent: Look.edge),
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Look.edge, vertical: 10),
              child: Row(spacing: 10, children: _nameAndCount(context, group)),
            ),
          ),
          if (group.name == 'Allergies') const _AllergiesSaid(whereAllergiesAreNow),
          if (group.name == 'Vital signs')
            const Padding(padding: EdgeInsets.fromLTRB(Look.edge, 0, Look.edge, 12), child: Text(whereReadingsAre)),
        ],
      ],
    ),
  );
}

/// All else there's to say of what was added, a tap away: the first records of each kind, and what its reader noticed that
/// needs no look. What does is never in here, nor are the app's [ownNotes].
class DetailsOf extends StatelessWidget {
  const DetailsOf(this.added, this.saved, {super.key, this.from});

  /// Its review before it was added; null: nobody here has it.
  final Review? added;

  /// Its review as it is now.
  final Review saved;

  /// The hospital it came from, of which there's what it didn't give.
  final FromHospital? from;

  @override
  Widget build(BuildContext context) {
    final added = this.added, small = Theme.of(context).textTheme.bodySmall;
    // (what was said before is often said again)
    final said = <String>{};
    final notes = [
      for (final it in [?added, saved])
        for (final note in it.notes)
          if (note.read && !note.open && !note.unread && said.add(note.said)) note.said,
    ];
    final missing = from == null ? const <String>[] : missingIn(from!.hospital, from!.fetched);
    if (added == null && notes.isEmpty && missing.isEmpty) return const SizedBox.shrink();
    const inset = EdgeInsets.symmetric(horizontal: Look.edge);
    Widget at(Widget child) => Padding(padding: inset, child: child);
    return Fold(
      'Details',
      padding: const EdgeInsets.only(bottom: Look.edge),
      child: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          for (final said in missing) at(Text(said)),
          if (added != null) ...[
            at(Text(_kindAndDays(context, added, from: from?.hospital), style: small)),
            if (added.already case final already?) at(Whole(already)),
            for (final group in added.groups)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [at(Heading(group.name, small: true)), ..._rowsOf(context, group)],
              ),
          ],
          if (notes.isNotEmpty) at(Heading(OfHospital.noticed(context), small: true)),
          for (final note in notes) at(Whole(note)),
        ],
      ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard(this.group, {required this.isOpen, required this.turn});
  final ReviewGroup group;
  final bool isOpen;
  final VoidCallback turn;

  @override
  Widget build(BuildContext context) {
    return Group(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Fold(isOpen: isOpen, turn: turn, children: _nameAndCount(context, group)),
          if (group.name == 'Allergies') const _AllergiesSaid(whereAllergiesAre),
          if (isOpen) ...[..._rowsOf(context, group), const SizedBox(height: 12)],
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
