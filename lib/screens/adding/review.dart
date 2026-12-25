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

/// What a file would bring, in the engine's words and order. Any of them can come out of the file: they're plain text here.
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

  /// Whether each question had to be answered as it was first here. Those come first, and stay where they are: an answer to
  /// one can make others wait no more.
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
            Text(widget.one.title, style: small),
            Text('${it.title}$days'),
            if (it.already case final already?) Whole(already),
          ],
        ),
        if (it.left case final left?) Note(left),
        if (it.said case final said? when widget.saysWhy) Note(said, key: widget.why),
        if (it.hasUnknown) const Note(cantAskSaid),
        for (final first in [true, false])
          for (final ask in it.asks)
            if ((_must[ask.id] ??= ask.must) == first) AskCard(ask, widget.one, key: widget.keyOf(ask.id)),
        for (final note in it.notes)
          if (note.open && !note.read) Note(note.said),
        for (final group in it.groups)
          _GroupCard(group, isOpen: open.contains(group.name), turn: () => _turn(group.name)),
        NotesOf(it, hasCards: false),
        if (it.later case final later?) Whole(later, style: small),
      ],
    );
  }
}

/// What there's to say of it besides its records. What the reader noticed is told apart from the app's own words, as it can
/// have a file's words in it.
class NotesOf extends StatelessWidget {
  const NotesOf(this.it, {super.key, this.hasCards = true});
  final Review it;

  /// Whether the app's own that are to be looked at first are here too.
  final bool hasCards;

  @override
  Widget build(BuildContext context) {
    final read = [
          for (final note in it.notes)
            if (note.read) note,
        ],
        warn = Look.of(context).warn;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Look.gap,
      children: [
        for (final note in it.notes)
          if (!note.read)
            if (!note.open) Whole(note.said) else if (hasCards) Note(note.said),
        if (read.isNotEmpty) ...[
          const Heading('Noticed while reading these files', small: true),
          for (final note in read)
            Group(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  note.open ? LucideIcon(Lucide.triangleAlert, color: warn) : const LucideIcon(Lucide.info),
                  Expanded(child: Whole(note.said)),
                ],
              ),
            ),
        ],
      ],
    );
  }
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
          MergeSemantics(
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
                      LucideIcon(icon, color: colour),
                      Expanded(child: Text(group.name, style: styles.titleMedium)),
                      Text('${group.n}', style: styles.titleMedium),
                      RotatedBox(quarterTurns: isOpen ? 2 : 0, child: const LucideIcon(Lucide.chevronDown)),
                    ],
                  ),
                ),
              ),
            ),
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
                child: Text('and ${group.more} more', style: styles.bodySmall),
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
