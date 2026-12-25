import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../may_save.dart';
import '../../meds.dart';
import '../../told.dart';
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
    told.add(said, med, day: told.day);
    leave();
  }

  /// Save and Cancel.
  /// [isFirst]: whether saving comes first on the page, as it does unless something wrong there has a way on that does.
  Widget buttons(VoidCallback save, {bool isFirst = true}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      if (saving) const Said('Saving…'),
      if (isFirst)
        FilledButton(onPressed: saving ? null : save, child: const Text('Save'))
      else
        OutlinedButton(onPressed: saving ? null : save, child: const Text('Save')),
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

/// Scrolls to what's said, once it's drawn.
void showAt(GlobalKey what) => WidgetsBinding.instance.addPostFrameCallback((_) {
  if (what.currentContext case final at?) {
    unawaited(Scrollable.ensureVisible(at, alignment: .3, duration: const Duration(milliseconds: 200)));
  }
});
