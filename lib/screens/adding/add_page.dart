import 'dart:async';

import 'package:flutter/semantics.dart' show FocusSemanticEvent;
import 'package:material_ui/material_ui.dart';

import '../../hospital/from_hospital.dart';
import '../../icon.dart';
import '../../imports.dart' show Added, KeptAs, Review, ReviewState;
import '../../intake.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../motion.dart';
import '../../opening.dart' show Profile;
import '../frame.dart';
import '../page.dart';
import '../question.dart';
import '../shape.dart';
import '../whole.dart';
import 'adding_around.dart';
import 'keep_form.dart';
import 'paper_fields.dart';
import 'review.dart';
import 'same_place.dart';

/// One lot of files: that it's read, what's in it, and what came of it. Leaving it changes nothing: a line on the tabs leads
/// back.
class AddPage extends StatefulWidget {
  const AddPage(
    this.one, {
    super.key,
    required this.profile,
    required this.now,
    required this.pickAnother,
    required this.seeNew,
    required this.openDocument,
    required this.bringBack,
  });
  final OneImport one;
  final Profile profile;

  /// The phone's clock.
  final DateTime Function() now;

  /// Each once this page is closed: [bringBack] leads to the page about a backup in the place of what's here.
  final VoidCallback pickAnother, bringBack;

  /// To what this one brought, by the number it has once it's saved.
  final void Function(int import) seeNew;
  final void Function(String id, String title) openDocument;

  @override
  State<AddPage> createState() => _AddPageState();
}

class _AddPageState extends State<AddPage> {
  OneImport get _one => widget.one;

  final _place = SamePlace();
  final _saidAt = ScrollController(); // of what was added
  final _cards = <String, GlobalKey>{}; // the questions', by id
  final _why = GlobalKey(); // the engine's words over them
  Review? _drawn;
  String? _line; // as drawn

  @override
  void dispose() {
    _place.dispose();
    _saidAt.dispose();
    super.dispose();
  }

  /// To the first question that has no answer, or else to what's wrong with them.
  void _goToOpen(Review it) {
    final open = it.asks.where((ask) => ask.must && _one.pickOf(ask) == null).firstOrNull;
    final card = (_cards[open?.id] ?? _why).currentContext ?? _cards[it.asks.firstOrNull?.id]?.currentContext;
    if (card == null) return;
    unawaited(
      Scrollable.ensureVisible(card, duration: Motion.of(context, Motion.quick)).then((_) {
        if (card.mounted) card.findRenderObject()!.sendSemanticsEvent(const FocusSemanticEvent());
      }),
    );
  }

  @override
  void initState() {
    super.initState();
    _one.shows(() => mounted && (_route?.isCurrent ?? false));
  }

  ModalRoute<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  void _close([VoidCallback? then]) {
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    OpenPages.close(Navigator.of(context), route);
    then?.call();
  }

  Future<void> _throwAway() async {
    final isPaper = _one.step == AddStep.keep, isMore = (_one.review?.keep?.n ?? 1) > 1;
    final sure = await Question.ask(
      context,
      title: !isPaper
          ? 'Stop adding this?'
          : isMore
          ? "Don't keep them?"
          : "Don't keep it?",
      about: [
        !isPaper
            ? 'None of it has been added.'
            : isMore
            ? "They aren't saved. Your own copies stay where they are."
            : "It isn't saved. Your own copy stays where it is.",
      ],
      does: !isPaper
          ? 'Stop adding'
          : isMore
          ? "Don't keep them"
          : "Don't keep it",
      loses: true,
    );
    if (sure && await _one.discard() && mounted) _close();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _one,
    builder: (context, _) {
      final step = _one.step;
      if (_one.broken case final broken?) {
        return _page(_one.title, [Heading(_one.title), Broken(broken, tryAgain: () => unawaited(_one.again()))]);
      }
      return switch (step) {
        AddStep.reading => _underWay('Reading'),
        AddStep.saving when _one.isGoingIn => _underWay('Adding'),
        AddStep.review || AddStep.saving => _review(step),
        AddStep.keep => _paper(
          'keep',
          'Keep as a document',
          KeepForm(_one, now: widget.now, throwAway: _throwAwaySoon),
        ),
        AddStep.saved when !_one.isThere => _page(_one.title, const [GreyShape(lines: 4)]),
        AddStep.saved when _one.undone != null => _undone(_one.undone!),
        AddStep.saved when _one.kept != null => _kept(_one.kept!),
        AddStep.saved => _saved(),
        AddStep.nothing || AddStep.failed => _over(step),
      };
    },
  );

  void _throwAwaySoon() => unawaited(_throwAway());

  Widget _paper(String key, String name, Widget child) =>
      RecordPage(key: ValueKey(key), profile: widget.profile, title: name, hasNotes: false, child: child);

  /// As a scan's end.
  Widget _kept(KeptAs it) => _paper(
    'kept',
    'Saved',
    PapersSaved(
      [for (final doc in it.docs) doc.title],
      said: it.said,
      who: widget.profile.name,
      see: switch (it.docs) {
        [final doc] => () => _close(() => widget.openDocument(doc.id, doc.title)),
        _ => null,
      },
      done: _close,
    ),
  );

  static const _goOnSaid = 'Pick an answer to go on';

  /// Each [name] is a page of its own to a screen reader, and scrolled by itself.
  Widget _page(
    String name,
    List<Widget> parts, {
    List<Widget> foot = const [],
    bool isMiddle = false,
    ScrollController? place,
  }) => RecordPage(
    key: ValueKey(name),
    profile: widget.profile,
    title: name,
    hasNotes: false,
    child: OfHospital(
      _one.from != null,
      child: WithFoot(foot: foot, isMiddle: isMiddle, place: place, children: parts),
    ),
  );

  /// A hospital's records have no file's name to say.
  String _doing(String does) =>
      _one.from == null ? '$does ${_one.title}' : "Adding to ${widget.profile.name}'s records";

  /// Of a hospital's, what an empty list would be taken for.
  List<Widget> get _emptyLists => [
    if (_one.from case final from?)
      if (emptyListsSaid(from) case final said?) Note(said),
  ];

  /// It's read, or added without a tap: nothing to do but to stop the reading.
  Widget _underWay(String does) => _page(
    _doing(does),
    [
      const Align(alignment: AlignmentDirectional.centerStart, child: IconBox(LucideIcon(Lucide.fileText))),
      Heading(_doing(does)),
      const ExcludeSemantics(child: LinearProgressIndicator()), // that it's read was said as the page came
      Text(
        _one.goesIn || _one.isGoingIn
            ? _one.from != null
                  ? "It goes straight into ${widget.profile.name}'s records, and you can take it back."
                  : "A health export goes straight into ${widget.profile.name}'s records, and you can take it back. Anything else, you check first."
            : "Nothing is added yet. You'll see what's in it first.",
      ),
      if (_one.isSlow) Said('Still reading. ${_one.from == null ? 'A big file' : 'This'} can take several minutes.'),
      if (_one.line case final line?) Said(line),
    ],
    foot: [
      if (_one.step == AddStep.reading)
        OutlinedButton(
          onPressed: _one.stopping ? null : () => unawaited(_one.stop()),
          child: Text(_one.stopping ? 'Stopping…' : 'Stop'),
        ),
    ],
    isMiddle: true,
  );

  bool get _isLarge => MediaQuery.textScalerOf(context).scale(16) > 24;

  Widget _review(AddStep step) {
    final it = _one.review, isOther = it?.mark != _drawn?.mark;
    if (it != _drawn) {
      // What was answered changes what's over the cards too, and with many questions which of them are here
      if (_one.lastAnswered case final id? when _drawn != null) _place.keep(_cards, id);
      _drawn = it;
    }
    // It says why this isn't what they saw, or isn't added: nobody may miss it
    if (_line != _one.line || isOther) {
      _line = _one.line;
      if (_line != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _place.hasClients ? _place.jumpTo(0) : null);
      }
    }
    // (with questions, what's in the way stands at the button; else it's no answer of theirs that's missing)
    final hasOpen =
        it != null &&
        it.state == ReviewState.review &&
        !it.canAdd &&
        (it.isReadAgain || it.asks.any((ask) => ask.must));
    // With large letters three buttons and a sentence would take the questions' place: then the sentence stands over them, and
    // the way to what's open is in the place of the button that can't be pressed yet
    final isLarge = _isLarge, isShort = it?.said != null && isLarge;
    void goesOn() => _goToOpen(it!);
    // What's on the screen now is what a tap adds
    if (it != null) WidgetsBinding.instance.addPostFrameCallback((_) => _one.drawn());
    return _page(
      'Check before adding',
      [
        if (it == null)
          const GreyShape(lines: 4)
        else ...[
          if (_one.line case final line?) Semantics(liveRegion: true, child: Note(line)),
          ReviewBody(_one, keyOf: (id) => _cards[id] ??= GlobalKey(), saysWhy: !hasOpen || isShort, why: _why),
        ],
      ],
      place: _place,
      foot: [
        if (it != null) ...[
          if (hasOpen && isLarge)
            FilledButton(onPressed: goesOn, child: Text(isShort ? 'See what to change' : _goOnSaid))
          else ...[
            if (hasOpen)
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
                onPressed: goesOn,
                child: Text(it.said ?? _goOnSaid),
              ),
            FilledButton(
              onPressed: _one.takes ? () => unawaited(_add(it)) : null,
              child: Text(step == AddStep.saving && !it.isReadAgain ? 'Adding…' : it.button ?? 'Add'),
            ),
          ],
          TextButton(
            style: _low,
            onPressed: step == AddStep.review ? () => unawaited(_throwAway()) : null,
            child: const Text("Don't add"),
          ),
        ],
      ],
    );
  }

  /// Another person's records are hard to take apart again, so where the files name one it's asked. Of a hospital's records it
  /// was, once they were here.
  Future<void> _add(Review it) async {
    if (_one.from == null) {
      if (it.othersSaid case final said?) {
        final who = widget.profile.name;
        final sure = await Question.ask(
          context,
          title: "Are these $who's records?",
          about: [said],
          does: "Add to $who's records",
          isLate: true,
        );
        if (!sure || !mounted || !_one.takes || _one.review?.mark != it.mark) return;
      }
    }
    await _one.save();
  }

  static final _low = TextButton.styleFrom(minimumSize: const Size(64, 52));

  Future<void> _undo() async {
    await _one.undo();
    // Why it didn't work stands at the top
    if (mounted && _one.notUndone != null && _saidAt.hasClients) _saidAt.jumpTo(0);
  }

  Widget _undone(Added it) => _page(
    'Taken out again',
    [
      const Heading('Taken out again'),
      Text(_one.title, style: Theme.of(context).textTheme.bodySmall),
      Text(
        "What ${_one.from == null ? 'this file brought' : 'came from ${_one.title}'} isn't in "
        "${widget.profile.name}'s records any more.",
      ),
      for (final said in it.notes) Note(said),
    ],
    foot: _late([
      if (_one.from == null) ...[
        FilledButton(onPressed: () => _close(widget.pickAnother), child: const Text('Choose another file')),
        OutlinedButton(onPressed: _close, child: const Text('Done')),
      ] else
        FilledButton(onPressed: _close, child: const Text('Done')),
    ]),
    isMiddle: true,
  );

  /// Buttons that a tap meant for what was there before doesn't get.
  static List<Widget> _late(List<Widget> buttons) => [
    Late(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: buttons),
    ),
  ];

  Widget _saved() {
    final it = _one.review!, added = _one.added, look = Look.of(context), who = widget.profile.name;
    return _page(
      'Added',
      [
        if (!_isLarge) // what came is then in sight
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: DecoratedBox(
              decoration: BoxDecoration(color: look.fill, shape: BoxShape.circle),
              child: SizedBox.square(
                dimension: 52,
                child: Center(child: LucideIcon(Lucide.check, color: look.onFill)),
              ),
            ),
          ),
        Heading(it.headline ?? 'Added'),
        Text(_one.title, style: Theme.of(context).textTheme.bodySmall),
        if (_one.notUndone case final said?) Semantics(liveRegion: true, child: Note(said)),
        ..._emptyLists,
        ...unreadIn(it),
        ...toLookAt(it),
        Text("In $who's records now."),
        ...ownNotes(added, it),
        LeftOut(added, it),
        if (_one.isBlind) const Text(ifAllergiesCame),
        if (added != null && added.groups.isNotEmpty) KindsOf(added.groups),
        if (it.later case final later?) Whole(later, style: Theme.of(context).textTheme.bodySmall),
        Text("To take them out again${it.import == null ? ',' : ': Undo here, or later'} $toAddedSaid."),
        DetailsOf(added, it, from: _one.from),
      ],
      foot: _late([
        if (it.import case final import?) ...[
          FilledButton(
            onPressed: _one.undoing ? null : () => _close(() => widget.seeNew(import)),
            child: const Text("See what's new"),
          ),
          OutlinedButton(
            onPressed: _one.undoing ? null : () => unawaited(_undo()),
            child: Text(_one.undoing ? 'Undoing…' : 'Undo'),
          ),
          TextButton(style: _low, onPressed: _close, child: const Text('Done')),
        ] else
          FilledButton(onPressed: _close, child: const Text('Done')),
      ]),
      isMiddle: true,
      place: _saidAt,
    );
  }

  /// As the engine begins what it says of a file with nothing in it but who the patient is.
  static const _emptySaid = 'This FHIR export has no records';

  Widget _over(AddStep step) {
    final it = _one.review;
    final from = _one.from;
    final said = from != null && step == AddStep.failed && (it?.said?.startsWith(_emptySaid) ?? false)
        ? '${from.hospital} has no records for ${_one.isOnlyPerson ? 'you' : widget.profile.name} yet.'
        : _one.ended ?? it?.said;
    final heading = _one.wasStopped
        ? 'Stopped'
        : _one.isBackup
        ? 'Nothing was added'
        : it?.headline ?? (step == AddStep.nothing ? 'Nothing was added' : "This couldn't be added");
    return _page(
      heading,
      [
        Heading(heading),
        Text(_one.title, style: Theme.of(context).textTheme.bodySmall),
        if (said != null) Whole(said),
        if (_one.isBackup)
          const Text("You'll choose the file once more there. If another app sent it, save it on this phone first."),
        if (it != null) ...[
          if (it.already case final already?) Whole(already),
          if (it.left case final left?) Note(left),
          NotesOf(it),
        ],
        ..._emptyLists,
        if (_one.from case final from?)
          for (final said in missingIn(from.hospital, from.fetched)) Text(said),
      ],
      foot: [
        if (_one.isBackup)
          FilledButton(onPressed: () => _close(widget.bringBack), child: const RoomyWords(bringBackSaid))
        else if (_one.from == null)
          FilledButton(onPressed: () => _close(widget.pickAnother), child: const Text('Choose another file')),
        if (_one.from == null)
          TextButton(style: _low, onPressed: _close, child: const Text('Close'))
        else
          FilledButton(onPressed: _close, child: const Text('Done')),
      ],
    );
  }
}

/// A page's parts, and under them buttons that stay at the bottom however long the page is. They have half of it at most,
/// so that a phone on its side still shows what they're about.
class WithFoot extends StatelessWidget {
  const WithFoot({super.key, required this.children, this.foot = const [], this.isMiddle = false, this.place});
  final List<Widget> children, foot;

  /// Whether the parts are in the middle where they don't fill the page.
  final bool isMiddle;

  /// Of the parts.
  final ScrollController? place;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, body) => SingleChildScrollView(
              controller: place,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: isMiddle ? body.maxHeight : 0),
                child: Center(
                  heightFactor: isMiddle ? null : 1,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Look.edge, 8, Look.edge, 24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: Look.widest),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        spacing: Look.gap,
                        children: children,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (foot.isNotEmpty) Foot(most: space.maxHeight / 2, children: foot),
      ],
    ),
  );
}

/// Buttons at the bottom of a page, [most] high at most: more are scrolled.
class Foot extends StatelessWidget {
  const Foot({super.key, required this.most, required this.children});
  final double most;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: Look.of(context).ring)),
    ),
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: most),
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.fromLTRB(Look.edge, 12, Look.edge, 12),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Look.widest),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: children),
          ),
        ),
      ),
    ),
  );
}
