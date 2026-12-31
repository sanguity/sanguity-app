import 'dart:async';

import 'package:flutter/semantics.dart' show FocusSemanticEvent;
import 'package:material_ui/material_ui.dart';

import '../../may_save.dart';
import '../../meds.dart';
import '../../motion.dart';
import '../../told.dart';
import '../adding/asks.dart' show AskCard;
import '../frame.dart';
import '../page.dart';
import '../question.dart';

/// What the two forms of Medications share: whether something in them isn't saved, and one save at a time.
abstract class FormOnPage<T extends StatefulWidget> extends State<T> {
  bool _saving = false;
  bool get saving => _saving;

  /// Whether what's in it differs from what it started with.
  bool get differs;

  /// What was sent and may be saved.
  final mayBe = MaySave();

  /// Whether the person said to leave without saving, or the page was taken away: then nothing more is sent. (Back asks
  /// nothing while there's nothing to lose, and what Save began goes on.)
  bool get isGivenUp => !isHere(this) && differs;

  /// To be called with every change of a field.
  void changed(VoidCallback what) {
    setState(what);
    _mark(differs);
  }

  void _mark(bool unsaved) => OpenPages.holdsUnsaved(context, 'form', unsaved, mayBeSaved: () => mayBe.holds);

  /// [what] sends it, once however often Save is tapped.
  Future<void> save(Future<void> Function() what) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await what();
    } finally {
      _saving = false;
      if (mounted) setState(() {});
    }
  }

  /// It's saved, so its page goes, with a question or a list of its own that may be over it.
  void leave() {
    if (!mounted) return;
    final page = ModalRoute.of(context), pages = Navigator.of(context);
    if (page == null || !page.isActive) return;
    _mark(false);
    OpenPages.close(pages, page);
  }

  /// An answer got lost, and what's there now can be what was sent: the page behind shows it, and the person is told to look,
  /// with what came in its place.
  void leaveUnsure(ToldList told, Med med) {
    final said = mayBe.said!;
    if (!isHere(this)) return told.failed(said, med);
    told.unsure(said, med);
    leave();
  }

  /// Save and Cancel.
  /// [does]: the words of the button that saves. [isFirst]: whether saving comes first on the page, as it does unless
  /// something wrong there has a way on that does.
  Widget buttons(VoidCallback save, {String does = 'Save', bool isFirst = true}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      if (saving) const Said('Saving…'),
      if (isFirst)
        FilledButton(onPressed: saving ? null : save, child: RoomyWords(does))
      else
        OutlinedButton(onPressed: saving ? null : save, child: RoomyWords(does)),
      TextButton(onPressed: () => Navigator.maybePop(context), child: const Text('Cancel')),
    ],
  );
}

/// Whether to save something, where another one before it may be saved.
/// [where] to look for it. [many]: they're results.
Future<bool> asksToSaveAgain(BuildContext context, String where, {bool many = false}) => Question.ask(
  context,
  title: many ? 'Save them again?' : 'Save it again?',
  about: [
    many
        ? 'The first ones may be saved. Look $where before you save them again, or they may be there twice.'
        : 'The first one may be saved. Look $where before you save it again, or there may be two.',
  ],
  does: 'Save again',
  isLate: true, // a second tap on Save isn't a yes to it
);

/// Asks before something is taken away; [about] is what.
Future<bool> areTheySure(BuildContext context, {required String title, required String about, required String yes}) =>
    Question.ask(context, title: title, about: [about], does: yes, loses: true);

/// Whether a page can still say something: not once it's been left, though it may still be going off the screen.
bool isHere(State state) => state.mounted && (ModalRoute.of(state.context)?.isActive ?? true);

/// Scrolls to what's said, once it's drawn; to something that's wrong or asked there, a screen reader goes too.
void showAt(GlobalKey what) => showFirst(() => [what]);

/// The same, of whichever of these is the first on the page by then.
void showFirst(Iterable<GlobalKey> Function() all) => WidgetsBinding.instance
  ..addPostFrameCallback((_) async {
    double top(BuildContext at) => (at.findRenderObject()! as RenderBox).localToGlobal(Offset.zero).dy;
    final there = [for (final key in all()) ?key.currentContext];
    if (there.isEmpty) return;
    final at = there.reduce((one, other) => top(other) < top(one) ? other : one);
    await Scrollable.ensureVisible(at, alignment: .3, duration: Motion.of(at, Motion.quick));
    if (at.mounted) _readAt(at);
  })
  ..ensureVisualUpdate();

/// Puts a screen reader's focus on the first thing in [at] that's wrong, or else on the question there. The keyboard stays as it
/// is.
void _readAt(BuildContext at) {
  Element? find(bool Function(Widget it) isIt) {
    Element? found;
    void look(Element one) {
      if (found != null) return;
      isIt(one.widget) ? found = one : one.visitChildren(look);
    }

    look(at as Element);
    return found;
  }

  final it = find((it) => it is Wrong) ?? (at.widget is AskCard ? find((it) => it is Heading) : null);
  it?.findRenderObject()?.sendSemanticsEvent(const FocusSemanticEvent());
}
