import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../imports.dart' show Keep;
import '../../intake.dart';
import '../../when.dart';
import '../frame.dart';
import '../page.dart';
import '../whole.dart';
import 'add_page.dart' show WithFoot;
import 'paper_fields.dart';
import 'review.dart' show NotesOf;

/// Files that nothing can be read out of, to be kept as documents: as a scan is saved.
class KeepForm extends StatefulWidget {
  const KeepForm(this.one, {super.key, required this.now, required this.throwAway});
  final OneImport one;
  final DateTime Function() now;

  /// Asks first.
  final VoidCallback throwAway;

  @override
  State<KeepForm> createState() => _KeepFormState();
}

class _KeepFormState extends State<KeepForm> {
  final _scroll = ScrollController();
  late final Keep _keep = widget.one.review!.keep!;
  late final _title = TextEditingController(text: _keep.title);
  DateTime? _day;
  bool _noDay = false; // they said that they don't know it: asked once
  bool _asOne = true;
  String? _line;

  bool get _hasPages => _keep.pictures > 1;

  /// Whether it's one document that comes of it: only that takes a title of the person's own.
  bool get _isOne => _keep.n == 1 || _hasPages && _asOne && _keep.pictures == _keep.n;

  @override
  void initState() {
    super.initState();
    _title.addListener(_changed);
    widget.one.addListener(_told);
  }

  @override
  void dispose() {
    widget.one.removeListener(_told);
    _scroll.dispose();
    _title.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    OpenPages.holdsUnsaved(
      context,
      'paper',
      widget.one.step == AddStep.keep && (_title.text != _keep.title || _day != null),
      mayBeSaved: () => widget.one.isKeeping,
    );
  }

  /// What's wrong stands over the fields: fixed beside the button it would hide them, with large letters.
  void _told() {
    _changed();
    if (_line == widget.one.line) return;
    _line = widget.one.line;
    if (_line != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted && _scroll.hasClients ? _scroll.jumpTo(0) : null);
    }
  }

  Future<void> _save() async {
    if (_day == null && !_noDay) {
      if (!await asksTheDay(context, widget.now, _dated)) return;
      _noDay = _day == null;
    }
    if (!mounted || !widget.one.takesKeep) return; // it can be another's meanwhile
    final title = _title.text.trim();
    unawaited(
      widget.one.keep(
        title: _isOne && title.isNotEmpty ? title : null,
        day: _day == null ? null : isoDay(_day!),
        one: _hasPages ? _asOne : _isOne,
      ),
    );
  }

  void _dated(DateTime? day) {
    setState(() => _day = day);
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final one = widget.one, small = Theme.of(context).textTheme.bodySmall, isFree = one.takesKeep;
    return WithFoot(
      place: _scroll,
      foot: [
        Late(
          child: FilledButton(
            onPressed: isFree ? () => unawaited(_save()) : null,
            child: Text(one.isKeeping ? 'Saving…' : 'Save'),
          ),
        ),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(64, 52)),
          onPressed: isFree ? widget.throwAway : null,
          child: Text(_keep.n == 1 ? "Don't keep it" : "Don't keep them"),
        ),
      ],
      children: [
        if (one.line case final line?) Semantics(liveRegion: true, child: Note(line)),
        Heading(_isOne ? 'Keep it in Papers?' : 'Keep them in Papers?'),
        Text(one.title, style: small),
        if (one.review!.said case final said?) Whole(said),
        if (one.review!.notes.isNotEmpty) NotesOf(one.review!), // why it couldn't be read
        if (_hasPages)
          SwitchListTile(
            value: _asOne,
            onChanged: isFree ? (on) => setState(() => _asOne = on) : null,
            title: const Text('Pages of one paper'),
            subtitle: Text('${_keep.pictures} photos, in the order you picked them'),
            contentPadding: EdgeInsets.zero,
          ),
        if (_isOne) PaperTitle(_title, enabled: isFree) else const Text("Each one is called by its file's name."),
        PaperDay(_day, now: widget.now, choose: isFree ? _dated : null),
      ],
    );
  }
}
