import 'dart:async';

import 'package:flutter/semantics.dart' show FocusSemanticEvent;
import 'package:material_ui/material_ui.dart';

import '../../icon.dart';
import '../../imports.dart' show Review, ReviewState;
import '../../intake.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../opening.dart' show Profile;
import '../frame.dart';
import '../page.dart';
import '../question.dart';
import '../whole.dart';
import 'adding_around.dart';
import 'review.dart';
import 'same_place.dart';

/// One lot of files: that it's read, what's in it, and what came of it. Leaving it changes nothing: a line on the tabs leads
/// back.
class AddPage extends StatefulWidget {
  const AddPage(
    this.one, {
    super.key,
    required this.profile,
    required this.pickAnother,
    required this.seeLabs,
    required this.makeBackup,
  });
  final OneImport one;
  final Profile profile;

  /// Each once this page is closed.
  final VoidCallback pickAnother, seeLabs, makeBackup;

  @override
  State<AddPage> createState() => _AddPageState();
}

class _AddPageState extends State<AddPage> {
  OneImport get _one => widget.one;

  final _place = SamePlace();
  final _cards = <String, GlobalKey>{}; // the questions', by id
  final _why = GlobalKey(); // the engine's words over them
  Review? _drawn;
  String? _line; // as drawn

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  /// To the first question that has no answer, or else to what's wrong with them.
  void _goToOpen(Review it) {
    final open = it.asks.where((ask) => ask.must && _one.pickOf(ask) == null).firstOrNull;
    final card = (_cards[open?.id] ?? _why).currentContext ?? _cards[it.asks.firstOrNull?.id]?.currentContext;
    if (card == null) return;
    unawaited(
      Scrollable.ensureVisible(
        card,
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 250),
      ).then((_) {
        if (card.mounted) card.findRenderObject()!.sendSemanticsEvent(const FocusSemanticEvent());
      }),
    );
  }

  @override
  void initState() {
    super.initState();
    _one.shows();
  }

  void _close([VoidCallback? then]) {
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    OpenPages.close(Navigator.of(context), route);
    then?.call();
  }

  Future<void> _throwAway() async {
    final sure = await Question.ask(
      context,
      title: 'Stop adding this?',
      about: const ['None of it has been added.'],
      does: 'Stop adding',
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
        return _page('Not there', [Heading(_one.title), Broken(broken, tryAgain: () => unawaited(_one.again()))]);
      }
      return switch (step) {
        AddStep.reading => _reading(),
        AddStep.review || AddStep.saving => _review(step),
        AddStep.saved => _saved(),
        AddStep.nothing || AddStep.failed => _over(step),
      };
    },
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
    child: WithFoot(foot: foot, isMiddle: isMiddle, place: place, children: parts),
  );

  Widget _reading() => _page(
    'Reading ${_one.title}',
    [
      const Align(alignment: AlignmentDirectional.centerStart, child: IconBox(LucideIcon(Lucide.fileText))),
      Heading('Reading ${_one.title}'),
      const ExcludeSemantics(child: LinearProgressIndicator()), // that it's read was said as the page came
      const Text("Nothing is added yet. You'll see what's in it first."),
      if (_one.isSlow) const Said('Still reading. A big file can take several minutes.'),
      if (_one.line case final line?) Said(line),
    ],
    foot: [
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
          const Waiting()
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
              onPressed: _one.takes ? () => unawaited(_one.save()) : null,
              child: Text(step == AddStep.saving && !it.isReadAgain ? 'Adding…' : it.button ?? 'Add'),
            ),
          ],
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(64, 52)),
            onPressed: step == AddStep.review ? () => unawaited(_throwAway()) : null,
            child: const Text("Don't add"),
          ),
        ],
      ],
    );
  }

  Widget _saved() {
    final it = _one.review!, look = Look.of(context), who = widget.profile.name;
    // With large letters what asks for a backup is still in sight: without the sign over the heading, and the button before why
    final isLarge = _isLarge;
    final makes = OutlinedButton(onPressed: () => _close(widget.makeBackup), child: const RoomyWords('Make a backup'));
    return _page(
      'Added',
      [
        if (!isLarge)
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
        if (it.later case final later?) Whole(later, style: Theme.of(context).textTheme.bodySmall),
        if (_one.asksBackup)
          Group(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                const Heading('Make a backup now?', small: true),
                if (isLarge) makes,
                const Text("These records are only on this phone. If it's lost, so are they."),
                if (!isLarge) makes,
              ],
            ),
          ),
        Text("In $who's records now. To take them out again: $inMoreSaid."),
        NotesOf(it),
      ],
      foot: [
        if (_one.hasLabs) FilledButton(onPressed: () => _close(widget.seeLabs), child: const Text("See what's new")),
        _one.hasLabs
            ? OutlinedButton(onPressed: _close, child: const Text('Done'))
            : FilledButton(onPressed: _close, child: const Text('Done')),
      ],
      isMiddle: true,
    );
  }

  Widget _over(AddStep step) {
    final it = _one.review;
    final said = _one.ended ?? it?.said;
    final heading = _one.wasStopped
        ? 'Stopped'
        : it?.headline ?? (step == AddStep.nothing ? 'Nothing was added' : "This couldn't be added");
    return _page(
      heading,
      [
        Heading(heading),
        Text(_one.title, style: Theme.of(context).textTheme.bodySmall),
        if (said != null) Whole(said),
        if (it != null) ...[
          if (it.already case final already?) Whole(already),
          if (it.left case final left?) Note(left),
          NotesOf(it),
        ],
      ],
      foot: [
        FilledButton(onPressed: () => _close(widget.pickAnother), child: const Text('Choose another file')),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(64, 52)),
          onPressed: _close,
          child: const Text('Close'),
        ),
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
