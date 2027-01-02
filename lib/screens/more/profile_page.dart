import 'dart:async';

import 'package:flutter/semantics.dart' show FocusSemanticEvent;
import 'package:material_ui/material_ui.dart' hide LockState;

import '../../changes.dart';
import '../../corrections.dart';
import '../../icon.dart';
import '../../lock/lock.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../may_save.dart';
import '../../more.dart';
import '../../opening.dart' show Profile;
import '../../when.dart';
import '../adding/add_sheet.dart' show SheetBody;
import '../came_field.dart';
import '../choose.dart';
import '../frame.dart';
import '../meds/form.dart' show isHere;
import '../over.dart';
import '../page.dart';
import '../shape.dart';
import '../whole.dart';
import 'range_page.dart';
import 'remove_page.dart';

/// What the person's profile page can do beyond the engine's form. The app has it.
class ProfileWays {
  const ProfileWays({
    required this.renamed,
    required this.addPerson,
    required this.remove,
    required this.say,
    required this.toBackups,
    this.instead,
  });

  /// What another name leads to where these are the made-up records, as with one they'd be taken for a person's own, and other
  /// units, which are everybody's on this phone and would stay for the person's own. null: they aren't.
  final VoidCallback? instead;

  /// The name may be another now.
  final VoidCallback renamed;
  final VoidCallback addPerson;

  /// Removes this one, with the name as it was typed. Throws what the engine does; once it ends well, the page is gone.
  final Future<void> Function(Profile profile, String name) remove;

  /// Says something whose page has gone, over whatever is there now.
  final void Function(String said) say;
  final VoidCallback toBackups;
}

/// Who somebody is and how their records are shown: the engine's form, drawn by the kinds of its fields.
class ProfileFormPage extends StatefulWidget {
  const ProfileFormPage({
    super.key,
    required this.profile,
    required this.more,
    required this.corrections,
    required this.lock,
    required this.changes,
    required this.ways,
    this.toRanges = false,
  });
  final Profile profile;
  final More more;

  /// Says why a field wasn't set once its page is left.
  final Corrections corrections;
  final Lock lock;
  final Changes changes;
  final ProfileWays ways;

  /// Whether the person's own ranges are brought into sight as they come.
  final bool toRanges;

  @override
  State<ProfileFormPage> createState() => _ProfileFormPageState();
}

class _ProfileFormPageState extends State<ProfileFormPage> {
  late final ShownProfile _form;
  final _wrong = <String, String>{}; // by the field: why it wasn't taken
  final _mayBe = <String, MaySave>{}; // what was sent of each and may be saved
  int _settled = 0; // how often it turned out that what's typed was saved
  ProfilePage? _seen;
  final _sending = <String>{};
  final _ranges = GlobalKey();
  bool _asksToRemove = false;
  Failure? _noQuestion;

  @override
  void initState() {
    super.initState();
    final ProfileFormPage(:changes, :ways) = widget;
    _form = ShownProfile(widget.lock, widget.more, (key) {
      if (key == 'name') ways.renamed();
      changes.told(); // its listeners ask for all that shows records or units
    });
    changes.addListener(_again);
    _form.addListener(_settle);
    _again();
  }

  @override
  void dispose() {
    widget.changes.removeListener(_again);
    _form.dispose();
    super.dispose();
  }

  void _again() => unawaited(_form.again());

  /// What the engine has now can be what may be saved: then it's known.
  void _settle() {
    final now = _form.now;
    if (now == null || identical(now, _seen)) return;
    if (_seen == null && widget.toRanges) unawaited(_showRanges());
    _seen = now;
    now.fields.forEach(_settleOne);
  }

  void _settleOne(ProfileField field) {
    final value = switch (field) {
      WordsField(:final value) || ChoiceField(:final value) => value,
      DayField(:final day) => day == null ? '' : isoDay(day),
      RangesField() => null, // these have a page of their own
    };
    final mayBe = _mayBe[field.key];
    if (value == null || mayBe == null || !mayBe.isUnknown || mayBe.isAnother(value)) return;
    mayBe.known();
    _wrong.remove(field.key);
    _settled++;
  }

  /// Whether this can't be another with the made-up records, and led elsewhere.
  bool _isInstead(ProfileField field) {
    final instead = widget.ways.instead;
    if (instead == null || field.key != 'name' && !field.key.startsWith('units.')) return false;
    instead();
    return true;
  }

  /// Whether it's set.
  Future<bool> _set(ProfileField field, Object? value) async {
    if (_isInstead(field)) return false;
    if (!_sending.add(field.key)) return false;
    setState(() => _wrong.remove(field.key));
    final mayBe = (_mayBe[field.key] ??= MaySave())..sends();
    final corrections = widget.corrections;
    final failure = await _form.set(field.key, value);
    _sending.remove(field.key);
    mayBe.ended(value is String ? value.trim() : '$value', failure);
    if (!isHere(this)) {
      if (failure != null) corrections.notDone(failure, mayBe: mayBe);
      return failure == null;
    }
    setState(() {
      if (failure != null && failure.notDone) _wrong[field.key] = failure.said; // else mayBe says it
      _form.now?.fields.forEach(_settleOne); // it can have been read again by now
    });
    return failure == null;
  }

  /// Scrolls to them, and leads a screen reader there: once the page has come in, as that's when it reads the page's name.
  Future<void> _showRanges() async {
    await WidgetsBinding.instance.endOfFrame;
    final at = _ranges.currentContext;
    if (at == null || !at.mounted) return;
    await Scrollable.ensureVisible(at, alignment: .3);
    if (!at.mounted) return;
    if (ModalRoute.of(at)?.animation case final comes? when !comes.isCompleted) {
      final there = Completer<void>();
      void look(AnimationStatus status) {
        if (!status.isAnimating && !there.isCompleted) there.complete();
      }

      comes.addStatusListener(look);
      await there.future;
      comes.removeStatusListener(look);
    }
    if (at.mounted && isHere(this)) at.findRenderObject()?.sendSemanticsEvent(const FocusSemanticEvent());
  }

  Future<void> _chooseFrom(ChoiceField field) async {
    if (_isInstead(field)) return;
    final value = await openSheet<String>(
      context,
      builder: (context) => SheetBody(
        field.label,
        children: [
          for (final it in field.options)
            ListTile(
              title: Text(it.said),
              selected: it.value == field.value,
              trailing: it.value == field.value ? const LucideIcon(Lucide.check) : null,
              onTap: () => Navigator.pop(context, it.value),
            ),
        ],
      ),
    );
    if (value != null && value != field.value && mounted) unawaited(_set(field, value));
  }

  Future<void> _chooseDay(DayField field) async {
    // What a calendar has to begin and end with; the engine says whether a day will do
    final first = DateTime(1900), now = DateTime.now(), last = DateTime(now.year, now.month, now.day);
    final from = field.day ?? DateTime(1980);
    final day = await chooseDay(
      context,
      from.isBefore(first)
          ? first
          : from.isAfter(last)
          ? last
          : from,
      first: first,
      last: last,
    );
    if (day != null && mounted) unawaited(_set(field, isoDay(day)));
  }

  /// [at]: which of them; null: another one.
  void _openRange(RangesField field, [int? at]) => unawaited(
    RecordPage.push(
      context,
      profile: widget.profile,
      page: (profile) => RangePage(
        profile: profile,
        field: field,
        at: at,
        set: (ranges) => _form.set(field.key, ranges),
        notSet: (failure, mayBe) => widget.corrections.notDone(failure, mayBe: mayBe),
      ),
    ),
  );

  /// What would go is asked for anew, so that the question is about what's there now.
  Future<void> _askToRemove() async {
    if (_asksToRemove) return;
    setState(() {
      _asksToRemove = true;
      _noQuestion = null;
    });
    ProfilePage? now;
    Failure? broken;
    try {
      now = await widget.more.page();
    } catch (error) {
      broken = Failure(error);
    }
    _asksToRemove = false;
    if (!mounted) return;
    // (not behind the lock, nor once something else is open over this page)
    final isHere = widget.lock.state == LockState.open && (ModalRoute.of(context)?.isCurrent ?? true);
    setState(() => _noQuestion = broken);
    if (now == null || !isHere) return;
    final removing = now.removing, name = now.name ?? widget.profile.name;
    unawaited(
      RecordPage.push(
        context,
        profile: widget.profile,
        page: (profile) => RemovePage(
          profile: profile,
          name: name,
          said: removing.said,
          backupSaid: removing.backup,
          confirm: removing.confirm,
          remove: (name) => widget.ways.remove(profile, name),
          say: widget.ways.say,
          toBackups: widget.ways.toBackups,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _form,
    builder: (context, _) => RecordPage(
      profile: widget.profile,
      title: 'Profile',
      child: PageBody(
        children: [
          const Heading('Profile'),
          ...switch ((_form.now, _form.broken)) {
            (final now?, _) => [if (now.unread case final said?) Note(said), ..._fields(now.fields), _foot(context)],
            (_, final broken?) => [Broken(broken, tryAgain: _again)],
            _ => const [GreyShape(lines: 5)],
          },
        ],
      ),
    ),
  );

  Widget _foot(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: Look.gap,
    children: [
      const Divider(),
      OutlinedButton(onPressed: widget.ways.addPerson, child: const Text(addPersonSaid)),
      OutlinedButton(
        style: OutlinedButton.styleFrom(
          foregroundColor: Look.of(context).crit,
          side: BorderSide(color: Look.of(context).crit),
        ),
        onPressed: _asksToRemove ? null : () => unawaited(_askToRemove()),
        child: RoomyWords('Remove ${widget.profile.name}'),
      ),
      if (_noQuestion case final broken?) broken.damaged ? Damaged(broken.said) : Wrong(broken.said),
    ],
  );

  /// The same words under fields that are beside each other stand once: in a heading over units, else under the last.
  Iterable<Widget> _fields(List<ProfileField> fields) sync* {
    for (var from = 0, to = 0; from < fields.length; from = to) {
      final under = fields[from].under;
      do {
        to++;
      } while ((under ?? '') != '' && to < fields.length && fields[to].under == under);
      final group = fields.sublist(from, to);
      final areUnits = group.length > 1 && group.every((field) => field.key.startsWith('units.'));
      for (final field in group) {
        final its = KeyedSubtree(
          key: ValueKey(field.key),
          child: _field(field, areUnits || field != group.last ? null : under),
        );
        yield !areUnits || field != group.first
            ? its
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [Heading('Units, ${under![0].toLowerCase()}${under.substring(1)}', small: true), its],
              );
      }
    }
  }

  Widget _field(ProfileField field, String? under) {
    final mayBe = _mayBe[field.key], isSending = _sending.contains(field.key);
    final all = mayBe?.and(_wrong[field.key]) ?? {?_wrong[field.key]};
    final wrong = all.isEmpty ? null : all.join('\n');
    return switch (field) {
      WordsField() => _Words(
        field,
        under: under,
        wrong: wrong,
        isSending: isSending,
        mayBeSaved: mayBe?.holds ?? false,
        settled: _settled,
        set: (words) => _set(field, words),
      ),
      DayField() => _around(under, wrong, [
        Chosen(
          label: field.label,
          value: isSending ? 'Saving…' : field.said,
          choose: isSending ? null : () => unawaited(_chooseDay(field)),
          clear: field.day == null || isSending ? null : () => unawaited(_set(field, '')),
          clears: 'Clear',
        ),
      ]),
      ChoiceField() => _around(under, wrong, [
        Chosen(
          label: field.label,
          value: isSending ? 'Saving…' : field.said,
          choose: isSending ? null : () => unawaited(_chooseFrom(field)),
        ),
      ]),
      RangesField() => _around(under, wrong, [
        Heading(key: _ranges, field.label, small: true),
        if (field.rows.isNotEmpty)
          Group(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (final (index, said) in field.rows.indexed) ...[
                  if (index > 0) const Divider(indent: Look.edge, endIndent: Look.edge),
                  MergeSemantics(
                    child: Semantics(
                      button: true,
                      hint: 'Change or remove it',
                      child: ListTile(
                        title: Whole(said),
                        trailing: const LucideIcon(Lucide.arrowRight),
                        onTap: () => _openRange(field, index),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        OutlinedButton(onPressed: () => _openRange(field), child: const Text('Add a range')),
      ]),
    };
  }

  static Widget _around(String? under, String? wrong, List<Widget> its) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [...its, if (under != null) _Under(under), if (wrong != null) Wrong(wrong)],
  );
}

class _Under extends StatelessWidget {
  const _Under(this.said);
  final String said;

  @override
  Widget build(BuildContext context) => Whole(said, style: Theme.of(context).textTheme.bodySmall);
}

/// A field that's typed. It's saved once that's confirmed, by the keyboard or its button; until then, and where the engine
/// says no, what was typed stays.
class _Words extends StatefulWidget {
  const _Words(
    this.field, {
    required this.under,
    required this.wrong,
    required this.isSending,
    required this.mayBeSaved,
    required this.settled,
    required this.set,
  });
  final WordsField field;
  final String? under, wrong;
  final bool isSending, mayBeSaved;

  /// Another number once it turned out that what's typed was saved.
  final int settled;
  final Future<bool> Function(String words) set;

  @override
  State<_Words> createState() => _WordsState();
}

class _WordsState extends State<_Words> {
  late final _words = CameField(widget.field.value);
  bool _differs = false;

  @override
  void didUpdateWidget(_Words old) {
    super.didUpdateWidget(old);
    // What's typed isn't taken away by an answer; what isn't being typed is as the engine has it
    if (!_differs && !widget.isSending && _words.sends != widget.field.value) _words.put(widget.field.value);
    if (_differs && old.settled != widget.settled && _words.sends.trim() == widget.field.value) {
      _differs = false;
      _words.put(widget.field.value);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) OpenPages.holdsUnsaved(context, widget.field.key, _differs, mayBeSaved: _mayBe);
      });
    }
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  void _typed() {
    final differs = _words.sends != widget.field.value;
    if (differs != _differs) setState(() => _differs = differs);
    OpenPages.holdsUnsaved(context, widget.field.key, differs, mayBeSaved: _mayBe);
  }

  bool _mayBe() => mounted && widget.mayBeSaved;

  Future<void> _save() async {
    if (widget.isSending || !_differs) return;
    FocusScope.of(context).unfocus();
    final done = await widget.set(_words.sends);
    if (!done || !mounted) return;
    setState(() => _differs = false);
    _words.put(widget.field.value);
    OpenPages.holdsUnsaved(context, widget.field.key, false);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      TextField(
        controller: _words,
        readOnly: widget.isSending,
        textCapitalization: TextCapitalization.words,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        autofillHints: null, // not left out: that's a field the autofill service is told of
        maxLines: null, // all of a long one
        keyboardType: TextInputType.text,
        textInputAction: TextInputAction.done,
        onChanged: (_) => _typed(),
        onSubmitted: (_) => unawaited(_save()),
        decoration: InputDecoration(
          labelText: widget.field.label,
          error: switch (widget.wrong) {
            final said? => Wrong(said),
            null => null,
          },
        ),
      ),
      if (widget.under case final under?) _Under(under),
      if (_differs)
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: FilledButton(
            onPressed: widget.isSending ? null : () => unawaited(_save()),
            child: Text(widget.isSending ? 'Saving…' : 'Save'),
          ),
        ),
    ],
  );
}
