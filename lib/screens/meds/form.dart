import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../engine/engine.dart' show brokeSaid;
import '../../look.dart';
import '../../meds.dart';
import '../../told.dart';
import '../frame.dart';
import '../page.dart';

/// What the two forms of Medications share: whether something in them isn't saved, and one save at a time.
abstract class FormOnPage<T extends StatefulWidget> extends State<T> {
  bool _saving = false;
  bool get saving => _saving;

  /// Whether what's in it differs from what it started with.
  bool get differs;

  /// Whether the person said to leave without saving, or the page was taken away: then nothing more is sent. (Back asks
  /// nothing while there's nothing to lose, and what Save began goes on.)
  bool get isGivenUp => !isHere(this) && differs;

  /// To be called with every change of a field.
  void changed(VoidCallback what) {
    setState(what);
    _mark(differs);
  }

  void _mark(bool unsaved) => OpenPages.holdsUnsaved(context, 'form', unsaved);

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

  /// An answer got lost, and what's there now can be what was sent: the page behind shows it, and the person is told to look.
  void leaveUnsure(ToldList told, Med med) {
    if (!isHere(this)) return told.failed(brokeSaid, med);
    told.add(brokeSaid, med, day: told.day);
    leave();
  }

  /// Save and Cancel.
  Widget buttons(VoidCallback save) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      if (saving) const Said('Saving…'),
      FilledButton(onPressed: saving ? null : save, child: const Text('Save')),
      TextButton(onPressed: () => Navigator.maybePop(context), child: const Text('Cancel')),
    ],
  );
}

/// Whether a page can still say something: not once it's been left, though it may still be going off the screen.
bool isHere(State state) => state.mounted && (ModalRoute.of(state.context)?.isActive ?? true);

/// Scrolls to what's said, once it's drawn.
void showAt(GlobalKey what) => WidgetsBinding.instance.addPostFrameCallback((_) {
  if (what.currentContext case final at?) {
    unawaited(Scrollable.ensureVisible(at, alignment: .3, duration: const Duration(milliseconds: 200)));
  }
});

/// A time and a day are asked for with Flutter's own dialogs, whose letters are big as they are. Larger than
/// this they'd be cut off on a small phone: "A" for AM, "2" for the 24th.
const _largest = 1.3;

Future<TimeOfDay?> askTime(BuildContext context, TimeOfDay from) => showTimePicker(
  context: context,
  initialTime: from,
  builder: (_, child) => MediaQuery.withClampedTextScaling(maxScaleFactor: _largest, child: child!),
);

Future<DateTime?> askDay(BuildContext context, DateTime from, {required DateTime first, required DateTime last}) =>
    showDatePicker(
      context: context,
      initialDate: from,
      firstDate: first,
      lastDate: last,
      builder: (_, child) => MediaQuery.withClampedTextScaling(maxScaleFactor: _largest, child: child!),
    );

/// Why something wasn't taken, said where it was typed.
class Wrong extends StatelessWidget {
  const Wrong(this.said, {super.key});
  final String said;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(said, style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: Look.of(context).crit)),
  );
}

/// A date or a time, chosen from the phone's own way of asking for one.
class Chosen extends StatelessWidget {
  const Chosen({super.key, required this.label, required this.value, required this.choose, this.clear, this.clears});
  final String label;

  /// As the phone writes it, or what it says of none.
  final String value;
  final VoidCallback? choose;

  /// Takes it away again, and what a button for that says.
  final VoidCallback? clear;
  final String? clears;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Group(
        padding: EdgeInsets.zero,
        child: MergeSemantics(
          child: Semantics(
            button: true,
            child: ListTile(title: Text(label), subtitle: Text(value), onTap: choose),
          ),
        ),
      ),
      if (clear != null)
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(onPressed: clear, child: Text(clears!)),
        ),
    ],
  );
}
