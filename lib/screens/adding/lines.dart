import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../adding.dart';
import '../../icon.dart';
import '../../intake.dart';
import '../../look.dart';
import '../../lucide.dart';
import '../../opening.dart' show Profile;
import 'adding_around.dart';

/// A long file's name with its middle left out: its ending says what kind it is.
String shortName(String name) {
  final all = name.characters;
  return all.length <= 32 ? name : '${all.take(20)}…${all.takeLast(11)}';
}

/// One person's tabs, and over them a line for each lot of files that's on its way to that person's records.
class AddingLines extends StatefulWidget {
  const AddingLines({super.key, required this.intake, required this.profile, required this.child});
  final Intake intake;
  final Profile profile;
  final Widget child;

  @override
  State<AddingLines> createState() => _AddingLinesState();
}

class _AddingLinesState extends State<AddingLines> {
  /// Less than this copying takes no word.
  static const _moment = Duration(milliseconds: 600);
  Timer? _copies;
  bool _saysCopying = false, _stopped = false;

  Adding get _adding => widget.intake.adding;

  @override
  void initState() {
    super.initState();
    _adding.addListener(_copying);
    _copying();
    unawaited(widget.intake.look(widget.profile));
  }

  @override
  void dispose() {
    _adding.removeListener(_copying);
    _copies?.cancel();
    super.dispose();
  }

  void _copying() {
    if (!_adding.copying) {
      _copies?.cancel();
      _copies = null;
      if (_saysCopying) setState(() => _saysCopying = _stopped = false);
    } else {
      _copies ??= Timer(_moment, () => setState(() => _saysCopying = true));
    }
  }

  Future<void> _stop() async {
    final AddingLines(:intake, :profile) = widget; // the lock can take these tabs away meanwhile
    if (await _adding.stop()) intake.tell(profile, stoppedSaid);
  }

  /// What a line says, whether that's read out as it comes, and its icon.
  static (String, bool, Lucide) _of(OneImport one, String title) => switch (one.step) {
    AddStep.reading => ('Reading $title', false, Lucide.fileText),
    AddStep.review => ('Ready to check: $title', true, Lucide.fileText),
    AddStep.keep => ('Keep as a document? $title', true, Lucide.fileText),
    AddStep.saving => ('Adding $title', false, Lucide.fileText),
    AddStep.saved => ('Added: $title', true, Lucide.check),
    AddStep.nothing => ('Nothing to add: $title', true, Lucide.info),
    AddStep.failed => ('Not added: $title', true, Lucide.info),
  };

  List<Widget> _lines(AddingAroundState around) => [
    if (_saysCopying)
      _Line(
        icon: Lucide.files,
        said: 'Copying…',
        isNews: true,
        button: 'Stop',
        press: _stopped
            ? null
            : () {
                setState(() => _stopped = true);
                unawaited(_stop());
              },
      ),
    if (around.waiting case final files?)
      _Line(
        icon: Lucide.files,
        said: 'Sent to Sanguity: ${shortName(titleOf(files.names))}',
        whole: 'Sent to Sanguity: ${titleOf(files.names)}',
        open: around.ask,
      ),
    for (final said in widget.intake.newsOf(widget.profile))
      _Line(
        icon: Lucide.info,
        said: said,
        isNews: true,
        button: 'OK',
        press: () => widget.intake.closeNews(widget.profile, said),
      ),
    for (final one in widget.intake.of(widget.profile))
      if ((_of(one, shortName(one.title)), _of(one, one.title)) case (
        (final said, final isNews, final icon),
        (final whole, _, _),
      ))
        _Line(key: ObjectKey(one), icon: icon, said: said, whole: whole, isNews: isNews, open: () => around.open(one)),
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListenableBuilder(
          listenable: Listenable.merge([widget.intake, AddingAround.of(context).later]),
          builder: (context, _) => ConstrainedBox(
            // The tab is there still; more of it for large letters, as in RecordNotes
            constraints: BoxConstraints(
              maxHeight: space.maxHeight * (MediaQuery.textScalerOf(context).scale(1) > 1.3 ? .5 : .35),
            ),
            child: SingleChildScrollView(
              primary: false,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _lines(AddingAround.of(context))),
            ),
          ),
        ),
        Expanded(child: widget.child),
      ],
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.icon,
    required this.said,
    this.whole,
    this.isNews = false,
    this.open,
    this.button,
    this.press,
  });
  final Lucide icon;
  final String said;

  /// For a screen reader, where [said] has less.
  final String? whole;
  final bool isNews;

  /// Where a tap on it leads, or else a button's words and what it does.
  final VoidCallback? open;
  final String? button;
  final VoidCallback? press;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final line = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        Look.edge,
        button == null ? 12 : 2,
        button == null ? Look.edge : 8,
        button == null ? 12 : 2,
      ),
      child: Row(
        spacing: 10,
        children: [
          LucideIcon(icon),
          Expanded(
            child: Semantics(liveRegion: isNews, label: whole ?? said, excludeSemantics: true, child: Text(said)),
          ),
          if (open != null) const LucideIcon(Lucide.arrowRight),
          if (button != null) TextButton(onPressed: press, child: Text(button!)),
        ],
      ),
    );
    return Material(
      color: look.surface,
      shape: Border(
        bottom: BorderSide(color: look.ring),
        top: BorderSide(color: look.ring),
      ),
      child: open == null
          ? line
          : MergeSemantics(
              child: Semantics(
                button: true,
                child: InkWell(onTap: open, child: line),
              ),
            ),
    );
  }
}
