import 'dart:async';

import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:material_ui/material_ui.dart' hide LockState;

import '../icon.dart';
import '../lock/lock.dart';
import '../look.dart';
import '../lucide.dart';
import '../opening.dart' show Profile;
import '../phone/page_camera.dart';
import '../phone/phone.dart';
import '../scanning.dart';
import '../when.dart';
import 'adding/add_page.dart' show Foot, WithFoot;
import 'adding/page_photo.dart';
import 'choose.dart';
import 'frame.dart';
import 'meds/form.dart' show asksToSaveAgain;
import 'page.dart';
import 'question.dart';
import 'scan_screen.dart';
import 'timeline/card.dart';

/// The pages of a scan: how each came out, their order, what the paper is called and its date, and saving them. The camera opens
/// over it at once.
class PagesScreen extends StatefulWidget {
  const PagesScreen(
    this.scan, {
    super.key,
    required this.profile,
    required this.phone,
    required this.camera,
    required this.lock,
    required this.now,
    required this.addFile,
    required this.open,
  });
  final Scan scan;
  final Profile profile;
  final Phone phone;
  final PageCamera Function() camera;
  final Lock lock;
  final DateTime Function() now;

  /// To the phone's file picker instead.
  final VoidCallback addFile;

  /// To the document it was saved as.
  final void Function(String id, String title) open;

  @override
  State<PagesScreen> createState() => _PagesScreenState();
}

class _PagesScreenState extends State<PagesScreen> {
  final _title = TextEditingController();
  final _scroll = ScrollController();
  String _told = ''; // what went wrong with the scan, as it was last drawn
  DateTime? _day;
  bool _scans = false; // the camera is open
  PhoneFailed? _why; // it can't be
  String? _settings; // why those didn't open

  Scan get _scan => widget.scan;
  Set<String> get _saidAll => _scan.mayBe.and(_scan.said);

  @override
  void initState() {
    super.initState();
    _scan.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_takes());
    });
  }

  @override
  void dispose() {
    _scan.removeListener(_changed);
    _title.dispose();
    _scroll.dispose();
    forgetPhotos();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    OpenPages.holdsUnsaved(context, 'pages', _scan.isUnsaved || _scan.inScanner, asks: _asks);
    final said = _saidAll.join('\n');
    if (said != _told && (_told = said).isNotEmpty) _toTheTop();
    setState(() {});
  }

  /// To what went wrong, which stands over the pages: fixed beside the button it would hide them, with large letters.
  void _toTheTop() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
  });

  /// Before the pages are thrown away. Not while they're being saved: it's a moment, and what came of it is to be seen. Nor under
  /// the phone's own scanner, where nobody would see the question.
  Future<bool> _asks() async {
    if (_scan.step == ScanStep.saving || _scan.inScanner) return false;
    final many = _scan.pages.length;
    return Question.ask(
      context,
      title: many == 1 ? 'Throw this page away?' : 'Throw these $many pages away?',
      about: [
        if (_scan.mayBe.holds)
          "This scan may be saved. Look under More, then Documents, before you scan the paper again."
        else
          many == 1 ? "It isn't saved yet." : "They aren't saved yet.",
      ],
      does: 'Throw away',
      loses: true,
    );
  }

  /// The camera: for more pages, or for one [again]. Without any page after it there's nothing to do here.
  Future<void> _takes({ScannedPage? again}) async {
    if (_scans) return;
    setState(() {
      _scans = true;
      _why = null;
      _settings = null;
    });
    PhoneFailed? why;
    if (widget.phone.scansItself) {
      try {
        await _scan.takeOwn(at: again);
      } on PhoneFailed catch (e) {
        why = e;
      }
    } else {
      why = await Navigator.push(
        context,
        MaterialPageRoute<PhoneFailed>(
          builder: (_) => ScanScreen(scan: _scan, camera: widget.camera, lock: widget.lock, again: again),
        ),
      );
    }
    if (!mounted) return;
    setState(() {
      _scans = false;
      _why = why;
    });
    if (why != null) _toTheTop();
    if (why == null && _scan.pages.isEmpty) _close();
  }

  void _close([VoidCallback? then]) {
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    OpenPages.close(Navigator.of(context), route);
    then?.call();
  }

  Future<void> _openSettings() async {
    try {
      await widget.phone.openSettings();
    } on PhoneFailed catch (e) {
      if (!mounted) return;
      setState(() => _settings = e.said);
      _toTheTop();
    }
  }

  Future<void> _chooseDay() async {
    final now = widget.now(), today = DateTime(now.year, now.month, now.day);
    final day = await chooseDay(context, _day ?? today, first: DateTime(1900), last: today);
    if (day != null && mounted) setState(() => _day = day);
  }

  Future<void> _save() async {
    if (_scan.isAnother && !await asksToSaveAgain(context, 'under More, then Documents,')) return;
    if (mounted) await _scan.save(title: _title.text, day: _day);
  }

  Future<void> _delete(ScannedPage page, int n) async {
    final sure = await Question.ask(context, title: 'Delete page $n?', does: 'Delete', loses: true);
    if (sure && mounted) _scan.delete(page);
  }

  @override
  Widget build(BuildContext context) {
    final many = _scan.pages.length;
    final (name, body) = switch (_scan.step) {
      ScanStep.saved => ('Saved', _saved()),
      _ when many > 0 => (many == 1 ? '1 page' : '$many pages', _pages(many)),
      _ => ('Scan a page', _none()),
    };
    return RecordPage(
      key: ValueKey(many == 0 ? name : 'pages'),
      profile: widget.profile,
      title: name,
      hasNotes: false,
      child: body,
    );
  }

  List<Widget> _whyNot(PhoneFailed why) => [
    Said(_settings ?? why.said),
    if (why is CameraOff) OutlinedButton(onPressed: _openSettings, child: const Text("Open the phone's settings")),
  ];

  Widget _none() => WithFoot(
    foot: [
      if (!_scans) ...[
        FilledButton(onPressed: _takes, child: Text(_why == null ? 'Take a photo' : 'Try again')),
        OutlinedButton(onPressed: () => _close(widget.addFile), child: const Text('Add a file')),
      ],
    ],
    children: [
      const Heading('Scan a page'),
      if (_why case final why?) ..._whyNot(why) else if (_scans) const Waiting() else const Text('No pages yet.'),
    ],
  );

  Widget _saved() => WithFoot(
    foot: [
      if (_scan.document case final id?)
        FilledButton(onPressed: () => _close(() => widget.open(id, _scan.title!)), child: const Text('See it')),
      _scan.document == null
          ? FilledButton(onPressed: _close, child: const Text('Done'))
          : OutlinedButton(onPressed: _close, child: const Text('Done')),
    ],
    children: [
      const Heading('Saved'),
      if (_scan.title case final title?) Text(title),
      Text("In ${widget.profile.name}'s documents now. To take it out again: $inMoreSaid."),
    ],
  );

  Widget _pages(int many) {
    final saves = _scan.step == ScanStep.saving;
    return LayoutBuilder(
      builder: (context, space) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            // While they're being saved nothing here is another's any more
            child: AbsorbPointer(
              absorbing: saves,
              child: LongPage(
                controller: _scroll,
                parts: [
                  _one(Heading(many == 1 ? '1 page' : '$many pages')),
                  if (_why case final why?) ...[for (final part in _whyNot(why)) _one(part)],
                  if (_saidAll case final all when all.isNotEmpty) _one(Wrongs(all)),
                  _one(
                    TextField(
                      controller: _title,
                      textCapitalization: TextCapitalization.sentences,
                      maxLength: 200,
                      // As high as a long one needs, and still one line
                      maxLines: null,
                      keyboardType: TextInputType.text,
                      textInputAction: TextInputAction.done,
                      inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
                      autocorrect: false,
                      enableSuggestions: false,
                      autofillHints: null,
                      enableIMEPersonalizedLearning: false, // it's of a person's records
                      decoration: const InputDecoration(labelText: 'Title', counterText: ''),
                    ),
                  ),
                  _one(
                    Chosen(
                      label: 'The date on the paper',
                      value: _day == null ? "Not set. Today's date will be used." : When(isoDay(_day!)).said(context),
                      choose: () => unawaited(_chooseDay()),
                      clear: _day == null ? null : () => setState(() => _day = null),
                      clears: 'Clear the date',
                    ),
                  ),
                  SliverList.separated(
                    itemCount: many,
                    separatorBuilder: (_, _) => const SizedBox(height: Look.gap),
                    itemBuilder: (context, index) => _page(_scan.pages[index], index + 1, many),
                  ),
                  _one(
                    _scan.isFull
                        ? const Text('One document can have up to $mostPages pages.')
                        : OutlinedButton(onPressed: _takes, child: const Text('Add a page')),
                  ),
                ],
              ),
            ),
          ),
          Foot(
            most: space.maxHeight / 2,
            children: [
              FilledButton(onPressed: saves ? null : () => unawaited(_save()), child: Text(saves ? 'Saving…' : 'Save')),
            ],
          ),
        ],
      ),
    );
  }

  static Widget _one(Widget part) => SliverToBoxAdapter(child: part);

  Widget _page(ScannedPage page, int n, int of) => Group(
    key: ObjectKey(page),
    padding: const EdgeInsets.all(8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(8, 4, 8, 4), child: Heading('Page $n', small: true)),
        PagePhoto(page, lock: widget.lock, said: 'How page $n came out'),
        Wrap(
          children: [
            _button(Lucide.camera, 'Take again', n, () => unawaited(_takes(again: page))),
            _button(Lucide.rotateCw, 'Turn', n, () => _scan.turn(page)),
            if (of > 1) ...[
              _button(Lucide.arrowUp, 'Move up', n, n == 1 ? null : () => _scan.move(page, -1)),
              _button(Lucide.arrowDown, 'Move down', n, n == of ? null : () => _scan.move(page, 1)),
            ],
          ],
        ),
        // Apart from the others, as it's the one that can't be taken back
        const Divider(),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: _button(Lucide.trash2, 'Delete', n, () => unawaited(_delete(page, n)), loses: true),
        ),
      ],
    ),
  );

  /// A screen reader hears which page it's of too.
  Widget _button(Lucide icon, String said, int n, VoidCallback? press, {bool loses = false}) {
    final look = Look.of(context), colour = press == null ? look.axis : (loses ? look.crit : look.ink);
    return TextButton.icon(
      style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: colour),
      onPressed: press,
      icon: LucideIcon(icon, color: colour),
      label: Text(said, semanticsLabel: '$said, page $n'),
    );
  }
}
